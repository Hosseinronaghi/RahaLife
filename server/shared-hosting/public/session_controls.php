<?php
declare(strict_types=1);

// Public session handles cannot authenticate an API call.
function sessionHandle(string $storedHash): string {
    return hash('sha256', "raha-session-v1\0" . $storedHash);
}

function sessionControls(array $config, string $path, string $method, string $owner): void {
    $list = $method === 'GET' && routeEndsWith($path, '/v1/account/sessions');
    $revoke = $method === 'POST' && routeEndsWith($path, '/v1/account/revoke-session');
    $change = $method === 'POST' && routeEndsWith($path, '/v1/account/change-password');
    if (!$list && !$revoke && !$change) return;
    if ($owner === 'personal') respond(403, ['error'=>'account_login_required']);
    $db = pdo($config);
    $current = hash('sha256', bearerToken());
    if ($list) {
        $statement = $db->prepare('SELECT token_hash, UNIX_TIMESTAMP(expires_at) AS expiry
            FROM raha_sessions WHERE account_id=? AND expires_at>NOW() ORDER BY expires_at DESC');
        $statement->execute([$owner]);
        $sessions = [];
        foreach ($statement as $row) {
            $sessions[] = ['id'=>sessionHandle($row['token_hash']),
                'current'=>hash_equals($current, $row['token_hash']), 'expiresAt'=>(int)$row['expiry']];
        }
        respond(200, ['sessions'=>$sessions]);
    }
    $dir = rtrim((string)$config['storage_dir'], DIRECTORY_SEPARATOR) . '/rate_limits';
    if (!rahaRateAllowed($dir, 'session-edit:'.$owner, 10, 900)) {
        header('Retry-After: 900');
        respond(429, ['error'=>'try_later']);
    }
    $body = readJsonBody();
    $password = $body['currentPassword'] ?? null;
    $new = $body['newPassword'] ?? null;
    $target = $body['sessionId'] ?? null;
    if (!is_string($password) || strlen($password)>512 ||
        ($change && (!is_string($new) || strlen($new)<10 || strlen($new)>512 || $new===$password)) ||
        ($revoke && (!is_string($target) || !preg_match('/^[a-f0-9]{64}$/D', $target)))) {
        respond(400, ['error'=>'invalid_request']);
    }
    $db->beginTransaction();
    $q = $db->prepare('SELECT password_hash FROM raha_users WHERE id=? FOR UPDATE');
    $q->execute([$owner]);
    $hash = $q->fetchColumn();
    $q = $db->prepare('SELECT token_hash FROM raha_sessions
        WHERE account_id=? AND expires_at>NOW() FOR UPDATE');
    $q->execute([$owner]);
    $active = $q->fetchAll(PDO::FETCH_COLUMN);
    if (!$hash || !in_array($current, $active, true) || !rahaPasswordVerify($password, $hash)) {
        $db->rollBack();
        respond(403, ['error'=>'reauthenticate']);
    }
    if ($change) {
        $db->prepare('UPDATE raha_users SET password_hash=? WHERE id=?')
            ->execute([rahaPasswordHash($new), $owner]);
        $db->prepare('DELETE FROM raha_sessions WHERE account_id=?')->execute([$owner]);
    } else {
        $match = null;
        foreach ($active as $token) {
            if ($current !== $token && hash_equals(sessionHandle($token), $target)) $match = $token;
        }
        if ($match === null) {
            $db->rollBack();
            respond(404, ['error'=>'session_not_found']);
        }
        $db->prepare('DELETE FROM raha_sessions WHERE token_hash=? AND account_id=?')
            ->execute([$match, $owner]);
    }
    $db->commit();
    respond(200, ['ok'=>true,'signInRequired'=>$change]);
}
