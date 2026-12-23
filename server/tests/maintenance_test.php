<?php
declare(strict_types=1);
// Exclusively a fixture in the disposable GitHub service database.
if (PHP_SAPI!=='cli' || getenv('GITHUB_ACTIONS') !== 'true' ||
    getenv('RAHA_DB_DSN') !== 'mysql:host=127.0.0.1;dbname=raha_test;charset=utf8mb4') exit(2);
require __DIR__.'/../shared-hosting/public/passwords.php';
require __DIR__.'/../shared-hosting/public/backup_store.php';
$db = new PDO(getenv('RAHA_DB_DSN'), getenv('RAHA_DB_USER'), getenv('RAHA_DB_PASSWORD'),
    [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]);
$root = sys_get_temp_dir().'/raha-'.bin2hex(random_bytes(6));
$id = bin2hex(random_bytes(16));
$db->prepare('INSERT INTO raha_users(id,username,password_hash) VALUES(?,?,?)')
    ->execute([$id,'fixture_'.$id,rahaPasswordHash('fixture-before')]);
$db->prepare('INSERT INTO raha_sessions(token_hash,account_id,expires_at) VALUES(?,?,DATE_ADD(NOW(),INTERVAL 1 DAY))')
    ->execute([bin2hex(random_bytes(32)), $id]);
writeBackup($root.'/'.$id, 'fixture data', 2);
putenv('RAHA_STORAGE_DIR='.$root);
putenv('RAHA_MAINTENANCE_OFFLINE=yes');
function exercise(string $mode,string $confirmation, bool $expectSuccess=true): void {
    global $id;
    $proc = proc_open([PHP_BINARY,__DIR__.'/../shared-hosting/account-maintenance.php',$mode,$id,$confirmation],
        [['pipe','r'],['pipe','w'],['pipe','w']], $pipes);
    fwrite($pipes[0],"synthetic-new-password\n");
    fclose($pipes[0]);
    $result = stream_get_contents($pipes[1]);
    $error = stream_get_contents($pipes[2]);
    fclose($pipes[1]);
    fclose($pipes[2]);
    if ((proc_close($proc)===0) !== $expectSuccess) throw new RuntimeException('Unexpected result '.$mode.' '.$error);
    if ($mode==='inspect' && json_decode($result,true)['rows']['raha_sessions']!==1) throw new RuntimeException('Preview');
}
exercise('inspect','');
exercise('purge','wrong',false);
exercise('reset','reset-'.$id);
$q=$db->prepare('SELECT password_hash FROM raha_users WHERE id=?');
$q->execute([$id]);
if (!rahaPasswordVerify('synthetic-new-password',$q->fetchColumn())) throw new RuntimeException('Reset failed');
$s=$db->prepare('SELECT COUNT(*) FROM raha_sessions WHERE account_id=?');
$s->execute([$id]);
if ($s->fetchColumn()!=0 || !is_file($root.'/'.$id.'/latest.rahabackup')) throw new RuntimeException('Session reset');
exercise('purge','purge-'.$id);
$q->execute([$id]);
if ($q->fetchColumn()!==false || !rmdir($root)) throw new RuntimeException('Purge failed');
echo "PASS disposable offline maintenance, refusal without confirmation, credential reset, session expiry, archive cleanup\n";
