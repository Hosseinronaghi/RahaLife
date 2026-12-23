<?php
declare(strict_types=1);
// This file belongs outside the public directory and needs database administrator access.
if (PHP_SAPI !== 'cli') { http_response_code(404); exit; }
require_once __DIR__.'/public/passwords.php';
$mode = $argv[1] ?? '';
$id = $argv[2] ?? '';
if (!in_array($mode, ['inspect','reset','purge'], true) || !preg_match('/^[0-9a-f]{32}$/D', $id)) {
    fwrite(STDERR,"Usage: php account-maintenance.php inspect|reset|purge ACCOUNT_ID\n");
    exit(2);
}
$config = is_file(__DIR__.'/config.local.php') ? require __DIR__.'/config.local.php' : [];
$db = new PDO($config['db_dsn'] ?? getenv('RAHA_DB_DSN'), $config['db_user'] ?? getenv('RAHA_DB_USER'),
    $config['db_password'] ?? getenv('RAHA_DB_PASSWORD'),
    [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION, PDO::ATTR_EMULATE_PREPARES=>false]);
$directory = rtrim($config['storage_dir'] ?? (getenv('RAHA_STORAGE_DIR') ?: __DIR__.'/storage'), '/');
$live = $directory.'/'.$id;
$staged = $directory.'/.retired-'.$id;
if (is_link($live) || is_link($staged)) throw new RuntimeException('Unexpected storage link');
function managedArchives(string $path): array {
    if (!is_dir($path)) return [];
    $files = [];
    foreach (new DirectoryIterator($path) as $entry) {
        if ($entry->isDot()) continue;
        $name = $entry->getFilename();
        if ($entry->isLink() || !$entry->isFile() ||
            !preg_match('/^(?:latest\.rahabackup|Raha-Life-Backup-[0-9TZ-]+[a-f0-9]{16}\.rahabackup|\.backup\.lock|upload-[A-Za-z0-9]+)$/D', $name)) {
            throw new RuntimeException('Unexpected file in account directory. Review before continuing.');
        }
        $files[] = $entry->getPathname();
    }
    return $files;
}
$rules = [
    'raha_sessions'=>'account_id=?', 'sync_changes'=>'owner_id=?', 'sync_entities'=>'owner_id=?',
    'connections'=>'low_id=? OR high_id=?', 'shared_records'=>'owner_id=? OR recipient_id=?',
    'direct_messages'=>'sender_id=? OR recipient_id=?', 'raha_users'=>'id=?'
];
$find = $db->prepare('SELECT username FROM raha_users WHERE id=?');
$find->execute([$id]);
$name = $find->fetchColumn();
if ($mode === 'inspect') {
    if (!$name) throw new RuntimeException('Unknown account');
    $counts = [];
    foreach ($rules as $table=>$where) {
        $q = $db->prepare("SELECT COUNT(*) FROM $table WHERE $where");
        $q->execute(array_fill(0, substr_count($where,'?'), $id));
        $counts[$table] = (int)$q->fetchColumn();
    }
    echo json_encode(['username'=>$name, 'rows'=>$counts, 'files'=>count(managedArchives($live))]),"\n";
    exit;
}
if (getenv('RAHA_MAINTENANCE_OFFLINE')!=='yes' || ($argv[3] ?? '') !== $mode.'-'.$id) {
    throw new RuntimeException('Stop all writers, inspect the account and confirm the exact operation.');
}
if (!$name) throw new RuntimeException('Unknown account. Inspect any retired directory manually.');
if ($mode === 'reset') {
    if (function_exists('stream_isatty') && stream_isatty(STDIN)) throw new RuntimeException('Pipe a new password via stdin');
    $password = rtrim((string)fgets(STDIN, 516), "\r\n");
    if (strlen($password)<10 || strlen($password)>512) throw new RuntimeException('Invalid password length');
    $replacement = rahaPasswordHash($password);
}
if (file_exists($staged)) throw new RuntimeException('Previous maintenance pending manual review.');
if ($mode === 'purge') managedArchives($live);
$moved = false;
$db->beginTransaction();
try {
    $q = $db->prepare('SELECT id FROM raha_users WHERE id=? FOR UPDATE');
    $q->execute([$id]);
    if ($q->fetchColumn() !== $id) throw new RuntimeException('Account changed');
    if ($mode === 'reset') {
        $db->prepare('UPDATE raha_users SET password_hash=? WHERE id=?')->execute([$replacement,$id]);
        $db->prepare('DELETE FROM raha_sessions WHERE account_id=?')->execute([$id]);
    } else {
        if (is_dir($live)) {
            if (!rename($live,$staged)) throw new RuntimeException('Cannot stage archives');
            $moved = true;
        }
        foreach ($rules as $table=>$where) {
            $db->prepare("DELETE FROM $table WHERE $where")->execute(array_fill(0, substr_count($where,'?'), $id));
        }
    }
    $db->commit();
} catch (Throwable $e) {
    if ($db->inTransaction()) {
        $db->rollBack();
        if ($moved && !rename($staged,$live)) throw new RuntimeException('Manual archive recovery required');
    }
    throw $e;
}
if ($moved) {
    foreach (managedArchives($staged) as $file) {
        if (!unlink($file)) throw new RuntimeException('Retired archive cleanup pending');
    }
    if (!rmdir($staged)) throw new RuntimeException('Retired directory cleanup pending');
}
echo "OK\n";
