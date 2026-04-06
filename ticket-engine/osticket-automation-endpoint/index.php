<?php

declare(strict_types=1);

/**
 * Bridge Automation Endpoint (reference implementation)
 *
 * This endpoint supports bridge worker event sync routes:
 * - GET  /bridge/v1/events
 * - POST /bridge/v1/events/ingest
 * - POST /bridge/v1/actions/reopen-or-followup
 * - POST /bridge/v1/actions/reply
 * - GET  /bridge/v1/health
 *
 * Default mode is log-only for action routes.
 * Optional SQL action mode can execute reopen/reply directly against osTicket DB.
 */

function json_response(int $statusCode, array $payload): void
{
    http_response_code($statusCode);
    header('Content-Type: application/json');
    echo json_encode($payload, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

function read_json_body(): array
{
    $raw = file_get_contents('php://input');
    if ($raw === false || trim($raw) === '') {
        return [];
    }

    $decoded = json_decode($raw, true);
    if (!is_array($decoded)) {
        json_response(400, ['ok' => false, 'error' => 'Request body must be valid JSON object']);
    }

    return $decoded;
}

function get_bearer_token(): string
{
    $header = $_SERVER['HTTP_AUTHORIZATION'] ?? '';
    if (stripos($header, 'Bearer ') !== 0) {
        return '';
    }

    return trim(substr($header, 7));
}

function require_auth(): void
{
    $expected = getenv('BRIDGE_AUTOMATION_TOKEN');
    if ($expected === false || trim($expected) === '') {
        return;
    }

    $provided = get_bearer_token();
    if ($provided === '' || !hash_equals($expected, $provided)) {
        json_response(401, ['ok' => false, 'error' => 'Unauthorized']);
    }
}

function env_bool(string $name, bool $default = false): bool
{
    $value = getenv($name);
    if ($value === false) {
        return $default;
    }

    $normalized = strtolower(trim((string)$value));
    if ($normalized === '') {
        return $default;
    }

    return in_array($normalized, ['1', 'true', 'yes', 'on'], true);
}

function format_html_body(string $text): string
{
    $escaped = htmlspecialchars(trim($text), ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    return nl2br($escaped, false);
}

function build_reopen_message(array $payload): string
{
    $lines = [];

    $reason = trim((string)($payload['reason'] ?? ''));
    if ($reason !== '') {
        $lines[] = 'Technical verification result: ' . $reason;
    }

    $hint = trim((string)($payload['hint'] ?? ''));
    if ($hint !== '') {
        $lines[] = 'Hint: ' . $hint;
    }

    $failedChecks = $payload['failedChecks'] ?? [];
    if (is_array($failedChecks) && !empty($failedChecks)) {
        $lines[] = 'Failed checks:';
        foreach ($failedChecks as $check) {
            if (!is_array($check)) {
                continue;
            }
            $name = trim((string)($check['name'] ?? 'check'));
            $details = trim((string)($check['details'] ?? ''));
            $line = '- ' . $name;
            if ($details !== '') {
                $line .= ': ' . $details;
            }
            $lines[] = $line;
        }
    }

    return trim(implode("\n", $lines));
}

final class BridgeStore
{
    private PDO $pdo;

    public function __construct(string $dbPath)
    {
        $dir = dirname($dbPath);
        if (!is_dir($dir)) {
            mkdir($dir, 0775, true);
        }

        $this->pdo = new PDO('sqlite:' . $dbPath);
        $this->pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $this->initialize();
    }

    private function initialize(): void
    {
        $this->pdo->exec(
            'CREATE TABLE IF NOT EXISTS bridge_events (
                id TEXT PRIMARY KEY,
                type TEXT NOT NULL,
                bridge_id TEXT,
                ticket_ref TEXT,
                command_text TEXT,
                text_body TEXT,
                meta_json TEXT,
                event_at TEXT,
                created_at TEXT NOT NULL
            )'
        );

        $this->pdo->exec('CREATE INDEX IF NOT EXISTS idx_bridge_events_created ON bridge_events(created_at)');
        $this->pdo->exec('CREATE INDEX IF NOT EXISTS idx_bridge_events_bridge_id ON bridge_events(bridge_id)');
        $this->pdo->exec('CREATE INDEX IF NOT EXISTS idx_bridge_events_ticket_ref ON bridge_events(ticket_ref)');

        $this->pdo->exec(
            'CREATE TABLE IF NOT EXISTS bridge_actions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                action_type TEXT NOT NULL,
                event_id TEXT,
                bridge_id TEXT,
                ticket_ref TEXT,
                payload_json TEXT NOT NULL,
                status TEXT NOT NULL,
                result_json TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            )'
        );

        $this->pdo->exec('CREATE INDEX IF NOT EXISTS idx_bridge_actions_created ON bridge_actions(created_at)');
        $this->pdo->exec('CREATE INDEX IF NOT EXISTS idx_bridge_actions_event ON bridge_actions(action_type, event_id)');
    }

    public function ingestEvents(array $events): int
    {
        $stmt = $this->pdo->prepare(
            'INSERT OR IGNORE INTO bridge_events (
                id, type, bridge_id, ticket_ref, command_text, text_body, meta_json, event_at, created_at
            ) VALUES (
                :id, :type, :bridge_id, :ticket_ref, :command_text, :text_body, :meta_json, :event_at, :created_at
            )'
        );

        $accepted = 0;
        $now = gmdate('c');

        foreach ($events as $event) {
            if (!is_array($event)) {
                continue;
            }

            $id = trim((string)($event['id'] ?? ''));
            $type = strtolower(trim((string)($event['type'] ?? '')));

            if ($id === '') {
                $id = 'evt-' . gmdate('YmdHis') . '-' . bin2hex(random_bytes(3));
            }

            if ($type === '') {
                continue;
            }

            $bridgeId = trim((string)($event['bridgeId'] ?? ($event['bridge_id'] ?? '')));
            $ticketRef = trim((string)($event['ticketRef'] ?? ($event['ticket_ref'] ?? '')));
            $command = trim((string)($event['command'] ?? ''));
            $text = trim((string)($event['text'] ?? ''));
            $meta = $event['meta'] ?? null;
            $eventAt = trim((string)($event['at'] ?? $now));

            $stmt->execute([
                ':id' => $id,
                ':type' => $type,
                ':bridge_id' => $bridgeId !== '' ? $bridgeId : null,
                ':ticket_ref' => $ticketRef !== '' ? $ticketRef : null,
                ':command_text' => $command !== '' ? $command : null,
                ':text_body' => $text !== '' ? $text : null,
                ':meta_json' => $meta !== null ? json_encode($meta, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE) : null,
                ':event_at' => $eventAt,
                ':created_at' => $now,
            ]);

            if ($stmt->rowCount() > 0) {
                $accepted++;
            }
        }

        return $accepted;
    }

    public function listEvents(string $since, int $limit): array
    {
        $limit = max(1, min($limit, 500));

        if ($since !== '') {
            $stmt = $this->pdo->prepare(
                'SELECT id, type, bridge_id, ticket_ref, command_text, text_body, meta_json, event_at
                 FROM bridge_events
                 WHERE id > :since
                 ORDER BY id ASC
                 LIMIT :limit'
            );
            $stmt->bindValue(':since', $since, PDO::PARAM_STR);
            $stmt->bindValue(':limit', $limit, PDO::PARAM_INT);
            $stmt->execute();
        } else {
            $stmt = $this->pdo->prepare(
                'SELECT id, type, bridge_id, ticket_ref, command_text, text_body, meta_json, event_at
                 FROM bridge_events
                 ORDER BY id ASC
                 LIMIT :limit'
            );
            $stmt->bindValue(':limit', $limit, PDO::PARAM_INT);
            $stmt->execute();
        }

        $rows = $stmt->fetchAll(PDO::FETCH_ASSOC);
        $events = [];

        foreach ($rows as $row) {
            $meta = null;
            if (!empty($row['meta_json'])) {
                $decoded = json_decode((string)$row['meta_json'], true);
                if (is_array($decoded)) {
                    $meta = $decoded;
                }
            }

            $event = [
                'id' => (string)$row['id'],
                'type' => (string)$row['type'],
                'ticketRef' => (string)($row['ticket_ref'] ?? ''),
                'bridgeId' => (string)($row['bridge_id'] ?? ''),
                'at' => (string)($row['event_at'] ?? ''),
            ];

            if (!empty($row['command_text'])) {
                $event['command'] = (string)$row['command_text'];
            }
            if (!empty($row['text_body'])) {
                $event['text'] = (string)$row['text_body'];
            }
            if ($meta !== null) {
                $event['meta'] = $meta;
            }

            $events[] = $event;
        }

        return $events;
    }

    public function queueAction(string $actionType, array $payload): int
    {
        $now = gmdate('c');

        $stmt = $this->pdo->prepare(
            'INSERT INTO bridge_actions (
                action_type, event_id, bridge_id, ticket_ref, payload_json, status, result_json, created_at, updated_at
            ) VALUES (
                :action_type, :event_id, :bridge_id, :ticket_ref, :payload_json, :status, :result_json, :created_at, :updated_at
            )'
        );

        $stmt->execute([
            ':action_type' => $actionType,
            ':event_id' => trim((string)($payload['eventId'] ?? '')) ?: null,
            ':bridge_id' => trim((string)($payload['bridgeId'] ?? '')) ?: null,
            ':ticket_ref' => trim((string)($payload['ticketRef'] ?? '')) ?: null,
            ':payload_json' => json_encode($payload, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE),
            ':status' => 'queued',
            ':result_json' => null,
            ':created_at' => $now,
            ':updated_at' => $now,
        ]);

        return (int)$this->pdo->lastInsertId();
    }

    public function findActionByEvent(string $actionType, string $eventId): ?array
    {
        if (trim($eventId) === '') {
            return null;
        }

        $stmt = $this->pdo->prepare(
            'SELECT id, status, result_json
             FROM bridge_actions
             WHERE action_type = :action_type AND event_id = :event_id
             ORDER BY id DESC
             LIMIT 1'
        );

        $stmt->execute([
            ':action_type' => $actionType,
            ':event_id' => $eventId,
        ]);

        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$row) {
            return null;
        }

        $result = null;
        if (!empty($row['result_json'])) {
            $decoded = json_decode((string)$row['result_json'], true);
            if (is_array($decoded)) {
                $result = $decoded;
            }
        }

        return [
            'id' => (int)$row['id'],
            'status' => (string)$row['status'],
            'result' => $result,
        ];
    }

    public function updateAction(int $actionId, string $status, array $result): void
    {
        $stmt = $this->pdo->prepare(
            'UPDATE bridge_actions
             SET status = :status,
                 result_json = :result_json,
                 updated_at = :updated_at
             WHERE id = :id'
        );

        $stmt->execute([
            ':status' => $status,
            ':result_json' => json_encode($result, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE),
            ':updated_at' => gmdate('c'),
            ':id' => $actionId,
        ]);
    }
}

final class OsTicketDbClient
{
    private mysqli $db;
    private string $prefix;

    public function __construct(array $config)
    {
        if (!extension_loaded('mysqli')) {
            throw new RuntimeException('mysqli extension is required for SQL action mode');
        }

        $host = trim((string)($config['host'] ?? '127.0.0.1'));
        $port = (int)($config['port'] ?? 3306);
        $user = trim((string)($config['user'] ?? ''));
        $pass = (string)($config['pass'] ?? '');
        $name = trim((string)($config['name'] ?? ''));
        $prefix = trim((string)($config['prefix'] ?? 'ost_'));

        if ($user === '' || $name === '') {
            throw new RuntimeException('BRIDGE_OST_DB_USER and BRIDGE_OST_DB_NAME are required for SQL action mode');
        }

        $this->prefix = preg_replace('/[^A-Za-z0-9_]/', '', $prefix) ?: 'ost_';
        $this->db = new mysqli($host, $user, $pass, $name, $port);
        if ($this->db->connect_errno !== 0) {
            throw new RuntimeException('osTicket DB connection failed: ' . $this->db->connect_error);
        }

        if (!$this->db->set_charset('utf8mb4')) {
            throw new RuntimeException('Failed to set osTicket DB charset to utf8mb4');
        }
    }

    private function table(string $baseName): string
    {
        return '`' . $this->prefix . $baseName . '`';
    }

    private function findTicketByNumber(string $ticketRef): ?array
    {
        $sql = 'SELECT ticket_id, number FROM ' . $this->table('ticket') . ' WHERE number = ? LIMIT 1';
        $stmt = $this->db->prepare($sql);
        if (!$stmt) {
            throw new RuntimeException('Failed to prepare ticket lookup query');
        }

        $stmt->bind_param('s', $ticketRef);
        $stmt->execute();
        $result = $stmt->get_result();
        $row = $result ? $result->fetch_assoc() : null;
        $stmt->close();

        if (!is_array($row)) {
            return null;
        }

        return [
            'ticket_id' => (int)$row['ticket_id'],
            'number' => (string)$row['number'],
        ];
    }

    private function findOpenStatusId(): ?int
    {
        $sql = 'SELECT id FROM ' . $this->table('ticket_status') . " WHERE state = 'open' ORDER BY id ASC LIMIT 1";
        $result = $this->db->query($sql);
        if (!$result) {
            throw new RuntimeException('Failed to query open ticket status');
        }

        $row = $result->fetch_assoc();
        $result->free();
        if (!is_array($row) || !isset($row['id'])) {
            return null;
        }

        return (int)$row['id'];
    }

    private function findPrimaryThreadId(int $ticketId): ?int
    {
        $sql = 'SELECT id FROM ' . $this->table('thread') . " WHERE object_id = ? AND object_type = 'T' LIMIT 1";
        $stmt = $this->db->prepare($sql);
        if (!$stmt) {
            throw new RuntimeException('Failed to prepare thread lookup query');
        }

        $stmt->bind_param('i', $ticketId);
        $stmt->execute();
        $result = $stmt->get_result();
        $row = $result ? $result->fetch_assoc() : null;
        $stmt->close();

        if (!is_array($row) || !isset($row['id'])) {
            return null;
        }

        return (int)$row['id'];
    }

    private function insertThreadReply(int $threadId, string $message, string $title): int
    {
        $body = format_html_body($message);

        $sql = 'INSERT INTO ' . $this->table('thread_entry') . ' (
                    pid, thread_id, staff_id, user_id, type, flags, poster, source, title, body, format, ip_address, created, updated
                ) VALUES (
                    0, ?, 0, 0, \'R\', 0, \'Bridge Automation\', \'API\', ?, ?, \'html\', \'127.0.0.1\', NOW(), NOW()
                )';

        $stmt = $this->db->prepare($sql);
        if (!$stmt) {
            throw new RuntimeException('Failed to prepare thread entry insert query');
        }

        $stmt->bind_param('iss', $threadId, $title, $body);
        $ok = $stmt->execute();
        $stmt->close();

        if (!$ok) {
            throw new RuntimeException('Failed to insert thread reply entry');
        }

        return (int)$this->db->insert_id;
    }

    private function touchThreadAndTicket(int $threadId, int $ticketId, bool $response): void
    {
        if ($response) {
            $threadSql = 'UPDATE ' . $this->table('thread') . ' SET lastresponse = NOW() WHERE id = ?';
        } else {
            $threadSql = 'UPDATE ' . $this->table('thread') . ' SET lastmessage = NOW() WHERE id = ?';
        }

        $threadStmt = $this->db->prepare($threadSql);
        if ($threadStmt) {
            $threadStmt->bind_param('i', $threadId);
            $threadStmt->execute();
            $threadStmt->close();
        }

        $ticketSql = 'UPDATE ' . $this->table('ticket') . ' SET lastupdate = NOW() WHERE ticket_id = ?';
        $ticketStmt = $this->db->prepare($ticketSql);
        if ($ticketStmt) {
            $ticketStmt->bind_param('i', $ticketId);
            $ticketStmt->execute();
            $ticketStmt->close();
        }
    }

    public function reopenOrFollowup(array $payload): array
    {
        $ticketRef = trim((string)($payload['ticketRef'] ?? ''));
        if ($ticketRef === '') {
            return [
                'ok' => false,
                'action' => 'noop',
                'error' => 'ticketRef is required',
            ];
        }

        $ticket = $this->findTicketByNumber($ticketRef);
        if ($ticket === null) {
            return [
                'ok' => false,
                'action' => 'noop',
                'ticketRef' => $ticketRef,
                'error' => 'ticket not found',
            ];
        }

        $openStatusId = $this->findOpenStatusId();
        if ($openStatusId === null) {
            return [
                'ok' => false,
                'action' => 'noop',
                'ticketRef' => $ticketRef,
                'error' => 'no open ticket status found',
            ];
        }

        $updateSql = 'UPDATE ' . $this->table('ticket') . ' SET
                          status_id = ?,
                          closed = NULL,
                          reopened = NOW(),
                          isanswered = 0,
                          lastupdate = NOW()
                      WHERE ticket_id = ?';

        $updateStmt = $this->db->prepare($updateSql);
        if (!$updateStmt) {
            throw new RuntimeException('Failed to prepare ticket reopen query');
        }

        $ticketId = (int)$ticket['ticket_id'];
        $updateStmt->bind_param('ii', $openStatusId, $ticketId);
        $updated = $updateStmt->execute();
        $updateStmt->close();

        if (!$updated) {
            throw new RuntimeException('Failed to reopen ticket');
        }

        $threadEntryId = '';
        $message = build_reopen_message($payload);
        $threadId = $this->findPrimaryThreadId($ticketId);
        if ($threadId !== null && $message !== '') {
            $threadEntryId = (string)$this->insertThreadReply($threadId, $message, 'Bridge Reopen Notice');
            $this->touchThreadAndTicket($threadId, $ticketId, true);
        }

        return [
            'ok' => true,
            'action' => 'reopened',
            'ticketRef' => $ticketRef,
            'followupTicketRef' => '',
            'threadEntryId' => $threadEntryId,
        ];
    }

    public function postReply(array $payload): array
    {
        $ticketRef = trim((string)($payload['ticketRef'] ?? ''));
        $message = trim((string)($payload['message'] ?? ''));

        if ($ticketRef === '' || $message === '') {
            return [
                'ok' => false,
                'posted' => false,
                'error' => 'ticketRef and message are required',
            ];
        }

        $ticket = $this->findTicketByNumber($ticketRef);
        if ($ticket === null) {
            return [
                'ok' => false,
                'posted' => false,
                'ticketRef' => $ticketRef,
                'error' => 'ticket not found',
            ];
        }

        $ticketId = (int)$ticket['ticket_id'];
        $threadId = $this->findPrimaryThreadId($ticketId);
        if ($threadId === null) {
            return [
                'ok' => false,
                'posted' => false,
                'ticketRef' => $ticketRef,
                'error' => 'ticket thread not found',
            ];
        }

        $threadEntryId = (string)$this->insertThreadReply($threadId, $message, 'Bridge Reply');
        $this->touchThreadAndTicket($threadId, $ticketId, true);

        return [
            'ok' => true,
            'posted' => true,
            'ticketRef' => $ticketRef,
            'threadEntryId' => $threadEntryId,
        ];
    }
}

function resolve_route(): string
{
    $uriPath = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH);
    $path = is_string($uriPath) ? $uriPath : '/';

    $prefix = '/bridge/v1';
    $pos = strpos($path, $prefix);
    if ($pos !== false) {
        $route = substr($path, $pos + strlen($prefix));
        return $route !== '' ? $route : '/';
    }

    return $path !== '' ? $path : '/';
}

require_auth();

$dbPath = getenv('BRIDGE_ENDPOINT_DB');
if ($dbPath === false || trim($dbPath) === '') {
    $dbPath = __DIR__ . '/data/bridge-endpoint.sqlite';
}

$store = new BridgeStore($dbPath);
$method = strtoupper($_SERVER['REQUEST_METHOD'] ?? 'GET');
$route = resolve_route();
$sqlActionMode = env_bool('BRIDGE_ACTION_SQL_MODE', false);

$dbConfig = [
    'host' => getenv('BRIDGE_OST_DB_HOST') ?: '127.0.0.1',
    'port' => (int)(getenv('BRIDGE_OST_DB_PORT') ?: 3306),
    'user' => getenv('BRIDGE_OST_DB_USER') ?: '',
    'pass' => getenv('BRIDGE_OST_DB_PASS') ?: '',
    'name' => getenv('BRIDGE_OST_DB_NAME') ?: '',
    'prefix' => getenv('BRIDGE_OST_DB_PREFIX') ?: 'ost_',
];

$dbClient = null;
$mode = $sqlActionMode ? 'sql' : 'log-only';

if ($method === 'GET' && $route === '/health') {
    json_response(200, [
        'ok' => true,
        'service' => 'bridge-automation-endpoint',
        'mode' => $mode,
    ]);
}

if ($method === 'GET' && $route === '/events') {
    $since = trim((string)($_GET['since'] ?? ''));
    $limit = (int)($_GET['limit'] ?? 50);

    $events = $store->listEvents($since, $limit);
    $nextCursor = $since;
    if (!empty($events)) {
        $last = end($events);
        if (is_array($last) && !empty($last['id'])) {
            $nextCursor = (string)$last['id'];
        }
    }

    json_response(200, [
        'ok' => true,
        'events' => $events,
        'nextCursor' => $nextCursor,
    ]);
}

if ($method === 'POST' && $route === '/events/ingest') {
    $body = read_json_body();
    $events = [];

    if (isset($body['events']) && is_array($body['events'])) {
        $events = $body['events'];
    } elseif (!empty($body)) {
        $events = [$body];
    }

    $accepted = $store->ingestEvents($events);
    json_response(200, [
        'ok' => true,
        'received' => count($events),
        'accepted' => $accepted,
    ]);
}

if ($method === 'POST' && $route === '/actions/reopen-or-followup') {
    $body = read_json_body();

    $eventId = trim((string)($body['eventId'] ?? ''));
    if ($eventId !== '') {
        $existing = $store->findActionByEvent('reopen-or-followup', $eventId);
        if (is_array($existing) && ($existing['status'] ?? '') === 'completed') {
            $result = is_array($existing['result']) ? $existing['result'] : ['ok' => true];
            $result['actionId'] = (int)$existing['id'];
            $result['mode'] = $mode;
            $result['duplicate'] = true;
            json_response(200, $result);
        }
    }

    $actionId = $store->queueAction('reopen-or-followup', $body);

    if ($sqlActionMode) {
        try {
            if ($dbClient === null) {
                $dbClient = new OsTicketDbClient($dbConfig);
            }

            $result = $dbClient->reopenOrFollowup($body);
            $status = !empty($result['ok']) ? 'completed' : 'failed';
            $store->updateAction($actionId, $status, $result);

            $response = $result;
            $response['actionId'] = $actionId;
            $response['mode'] = $mode;
            json_response(!empty($result['ok']) ? 200 : 422, $response);
        } catch (Throwable $e) {
            $error = ['ok' => false, 'error' => $e->getMessage()];
            $store->updateAction($actionId, 'failed', $error);

            json_response(500, [
                'ok' => false,
                'action' => 'noop',
                'mode' => $mode,
                'actionId' => $actionId,
                'error' => 'SQL action mode failure: ' . $e->getMessage(),
            ]);
        }
    }

    json_response(200, [
        'ok' => true,
        'action' => 'queued',
        'mode' => $mode,
        'actionId' => $actionId,
        'ticketRef' => (string)($body['ticketRef'] ?? ''),
        'bridgeId' => (string)($body['bridgeId'] ?? ''),
    ]);
}

if ($method === 'POST' && $route === '/actions/reply') {
    $body = read_json_body();

    $eventId = trim((string)($body['eventId'] ?? ''));
    if ($eventId !== '') {
        $existing = $store->findActionByEvent('reply', $eventId);
        if (is_array($existing) && ($existing['status'] ?? '') === 'completed') {
            $result = is_array($existing['result']) ? $existing['result'] : ['ok' => true, 'posted' => true];
            $result['actionId'] = (int)$existing['id'];
            $result['mode'] = $mode;
            $result['duplicate'] = true;
            json_response(200, $result);
        }
    }

    $actionId = $store->queueAction('reply', $body);

    if ($sqlActionMode) {
        try {
            if ($dbClient === null) {
                $dbClient = new OsTicketDbClient($dbConfig);
            }

            $result = $dbClient->postReply($body);
            $status = !empty($result['ok']) ? 'completed' : 'failed';
            $store->updateAction($actionId, $status, $result);

            $response = $result;
            $response['actionId'] = $actionId;
            $response['mode'] = $mode;
            json_response(!empty($result['ok']) ? 200 : 422, $response);
        } catch (Throwable $e) {
            $error = ['ok' => false, 'error' => $e->getMessage()];
            $store->updateAction($actionId, 'failed', $error);

            json_response(500, [
                'ok' => false,
                'posted' => false,
                'mode' => $mode,
                'actionId' => $actionId,
                'error' => 'SQL action mode failure: ' . $e->getMessage(),
            ]);
        }
    }

    json_response(200, [
        'ok' => true,
        'posted' => false,
        'mode' => $mode,
        'actionId' => $actionId,
        'ticketRef' => (string)($body['ticketRef'] ?? ''),
        'bridgeId' => (string)($body['bridgeId'] ?? ''),
    ]);
}

json_response(404, [
    'ok' => false,
    'error' => 'Route not found',
    'method' => $method,
    'route' => $route,
]);
