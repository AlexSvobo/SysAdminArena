<?php

if (!class_exists('Plugin')) {
    return;
}

class BridgeAutomationPlugin extends Plugin
{
    private static $signalsConnected = false;

    public function init()
    {
        try {
            if (method_exists($this, 'isActive') && !$this->isActive()) {
                return;
            }

            $this->bootstrap();
        } catch (Throwable $t) {
            error_log('[BridgeAutomationPlugin] init failed: ' . $t->getMessage());
        }
    }

    public function bootstrap()
    {
        if (self::$signalsConnected) {
            return;
        }

        if (!class_exists('Signal')) {
            error_log('[BridgeAutomationPlugin] Signal class not available; plugin inactive');
            return;
        }

        $this->connectSignal('object.created', 'onObjectCreated');
        $this->connectSignal('object.edited', 'onObjectEdited');
        $this->connectSignal('threadentry.created', 'onThreadEntryCreated');
        $this->connectSignal('threadentry.appended', 'onThreadEntryCreated');
        self::$signalsConnected = true;

        if ($this->isDebugEnabled()) {
            error_log('[BridgeAutomationPlugin] bootstrap complete');
        }
    }

    protected function connectSignal($signal, $method)
    {
        try {
            Signal::connect($signal, array($this, $method));
        } catch (Throwable $t) {
            error_log('[BridgeAutomationPlugin] signal connect failed for ' . $signal . ': ' . $t->getMessage());
        }
    }

    public function onObjectCreated($object, &$data = null)
    {
        try {
            if (!$this->isTicketObject($object, $data)) {
                return;
            }

            $eventType = $this->extractObjectEventType($data);
            if ($eventType !== 'closed') {
                if ($this->isDebugEnabled()) {
                    error_log('[BridgeAutomationPlugin] object.created ignored type=' . ($eventType !== '' ? $eventType : '(empty)'));
                }
                return;
            }

            $event = array(
                'id' => $this->newEventId(),
                'type' => 'ticket_closed',
                'ticketRef' => $this->extractTicketRef($object, $data),
                'bridgeId' => $this->extractBridgeId($object, $data),
                'at' => gmdate('c'),
                'meta' => array(
                    'source' => 'osticket-plugin',
                    'signal' => 'object.created',
                    'eventType' => $eventType,
                ),
            );

            $this->publishEvent($event);
        } catch (Throwable $t) {
            error_log('[BridgeAutomationPlugin] onObjectCreated failed: ' . $t->getMessage());
        }
    }

    public function onObjectEdited($object, &$data = null)
    {
        try {
            if (!$this->isTicketObject($object, $data)) {
                return;
            }

            $eventType = $this->extractObjectEventType($data);
            if ($eventType !== 'closed') {
                if ($this->isDebugEnabled()) {
                    error_log('[BridgeAutomationPlugin] object.edited ignored type=' . ($eventType !== '' ? $eventType : '(empty)'));
                }
                return;
            }

            $event = array(
                'id' => $this->newEventId(),
                'type' => 'ticket_closed',
                'ticketRef' => $this->extractTicketRef($object, $data),
                'bridgeId' => $this->extractBridgeId($object, $data),
                'at' => gmdate('c'),
                'meta' => array(
                    'source' => 'osticket-plugin',
                    'signal' => 'object.edited',
                    'eventType' => $eventType,
                ),
            );

            $this->publishEvent($event);
        } catch (Throwable $t) {
            error_log('[BridgeAutomationPlugin] onObjectEdited failed: ' . $t->getMessage());
        }
    }

    public function onThreadEntryCreated($object, &$data = null)
    {
        try {
            $rawText = $this->extractText($object, $data);
            if ($rawText === '') {
                if ($this->isDebugEnabled()) {
                    error_log('[BridgeAutomationPlugin] threadentry ignored: empty text');
                }
                return;
            }

            $regex = $this->getHintCommandRegex();
            $commandText = $this->findHintCommand($regex, $rawText);
            if ($commandText === '') {
                if ($this->isDebugEnabled()) {
                    error_log('[BridgeAutomationPlugin] threadentry ignored: no hint command match');
                }
                return;
            }

            $event = array(
                'id' => $this->newEventId(),
                'type' => 'thread_command',
                'ticketRef' => $this->extractTicketRef($object, $data),
                'bridgeId' => $this->extractBridgeId($object, $data),
                'command' => $commandText,
                'text' => $commandText,
                'at' => gmdate('c'),
                'meta' => array(
                    'source' => 'osticket-plugin',
                    'signal' => 'threadentry_created_like',
                ),
            );

            $this->publishEvent($event);
        } catch (Throwable $t) {
            error_log('[BridgeAutomationPlugin] onThreadEntryCreated failed: ' . $t->getMessage());
        }
    }

    protected function publishEvent(array $event)
    {
        $baseUrl = $this->getAutomationUrl();
        if ($baseUrl === '') {
            if ($this->isDebugEnabled()) {
                error_log('[BridgeAutomationPlugin] BRIDGE_AUTOMATION_URL is empty; event skipped');
            }
            return;
        }

        $url = rtrim($baseUrl, '/') . '/events/ingest';
        $payload = array('events' => array($event));
        $json = json_encode($payload, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
        if ($json === false) {
            return;
        }

        $headers = array('Content-Type: application/json');
        $token = $this->getAutomationToken();
        if ($token !== '') {
            $headers[] = 'Authorization: Bearer ' . $token;
        }

        if (function_exists('curl_init')) {
            $ch = curl_init($url);
            curl_setopt($ch, CURLOPT_POST, true);
            curl_setopt($ch, CURLOPT_RETURNTRANSFER, true);
            curl_setopt($ch, CURLOPT_HTTPHEADER, $headers);
            curl_setopt($ch, CURLOPT_POSTFIELDS, $json);
            curl_setopt($ch, CURLOPT_CONNECTTIMEOUT, 2);
            curl_setopt($ch, CURLOPT_TIMEOUT, 4);
            $response = curl_exec($ch);
            $httpCode = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
            $curlErr = curl_error($ch);
            curl_close($ch);

            if ($response === false || $httpCode >= 300) {
                error_log('[BridgeAutomationPlugin] event publish failed: http=' . $httpCode . ' error=' . $curlErr);
            } elseif ($this->isDebugEnabled()) {
                error_log('[BridgeAutomationPlugin] event published type=' . (string)($event['type'] ?? '') . ' bridgeId=' . (string)($event['bridgeId'] ?? '') . ' ticketRef=' . (string)($event['ticketRef'] ?? ''));
            }

            return;
        }

        $context = stream_context_create(array(
            'http' => array(
                'method' => 'POST',
                'header' => implode("\r\n", $headers),
                'content' => $json,
                'timeout' => 4,
                'ignore_errors' => true,
            ),
        ));

        $response = @file_get_contents($url, false, $context);
        if ($response === false) {
            error_log('[BridgeAutomationPlugin] event publish failed via stream transport');
        } elseif ($this->isDebugEnabled()) {
            error_log('[BridgeAutomationPlugin] event published via stream transport type=' . (string)($event['type'] ?? ''));
        }
    }

    protected function isDebugEnabled()
    {
        $raw = getenv('BRIDGE_AUTOMATION_DEBUG');
        if (!is_string($raw)) {
            return false;
        }

        $value = strtolower(trim($raw));
        return in_array($value, array('1', 'true', 'yes', 'on'), true);
    }

    protected function extractObjectEventType($data)
    {
        if (is_array($data) && isset($data['type']) && is_scalar($data['type'])) {
            return strtolower(trim((string)$data['type']));
        }

        return '';
    }

    protected function isTicketLikeObject($candidate)
    {
        if (!is_object($candidate)) {
            return false;
        }

        if ($this->callMethodIfExists($candidate, 'getNumber') !== null) {
            return true;
        }

        if ($this->callMethodIfExists($candidate, 'getStatusId') !== null) {
            return true;
        }

        if ($this->callMethodIfExists($candidate, 'getStatus') !== null) {
            return true;
        }

        return false;
    }

    protected function isTicketObject($object, $data)
    {
        return $this->isTicketLikeObject($this->extractTicketObject($object, $data));
    }

    protected function getAutomationUrl()
    {
        $url = getenv('BRIDGE_AUTOMATION_URL');
        if (is_string($url) && trim($url) !== '') {
            return trim($url);
        }

        return '';
    }

    protected function getAutomationToken()
    {
        $token = getenv('BRIDGE_AUTOMATION_TOKEN');
        if (is_string($token) && trim($token) !== '') {
            return trim($token);
        }

        return '';
    }

    protected function getHintCommandRegex()
    {
        $regex = getenv('BRIDGE_HINT_COMMAND_REGEX');
        if (is_string($regex) && trim($regex) !== '') {
            return trim($regex);
        }

        return '/^(?:\/hint|hint)(?:\s+[0-9]+)?$/i';
    }

    protected function normalizeWhitespace($text)
    {
        $value = trim((string)$text);
        if ($value === '') {
            return '';
        }

        return preg_replace('/\s+/u', ' ', $value);
    }

    protected function toPlainText($value)
    {
        $raw = trim((string)$value);
        if ($raw === '') {
            return '';
        }

        $decoded = html_entity_decode($raw, ENT_QUOTES | ENT_HTML5, 'UTF-8');
        $stripped = trim(strip_tags($decoded));
        return $stripped !== '' ? $stripped : $decoded;
    }

    protected function findHintCommand($regex, $rawText)
    {
        $candidates = array();

        $raw = $this->normalizeWhitespace($rawText);
        if ($raw !== '') {
            $candidates[] = $raw;
        }

        $plain = $this->toPlainText($rawText);
        if ($plain !== '') {
            $allLines = preg_split('/\r\n|\r|\n/', $plain);
            if (is_array($allLines)) {
                foreach ($allLines as $line) {
                    $line = $this->normalizeWhitespace($line);
                    if ($line !== '') {
                        $candidates[] = $line;
                    }
                }
            }

            $flat = $this->normalizeWhitespace($plain);
            if ($flat !== '') {
                $candidates[] = $flat;
            }
        }

        $seen = array();
        foreach ($candidates as $candidate) {
            $key = strtolower($candidate);
            if (isset($seen[$key])) {
                continue;
            }
            $seen[$key] = true;

            try {
                if (preg_match($regex, $candidate) === 1) {
                    return $candidate;
                }
            } catch (Throwable $t) {
                return '';
            }

            if (preg_match('/^(?:\/hint|hint)(?:\s+[0-9]+)?$/i', $candidate) === 1) {
                return strtolower($candidate);
            }
        }

        if ($plain !== '' && preg_match('/(?:^|\s)(\/hint|hint)(?:\s+([0-9]+))?(?:\s|$)/i', $plain, $match) === 1) {
            $command = strtolower($match[1]);
            if (!empty($match[2])) {
                $command .= ' ' . $match[2];
            }
            return $command;
        }

        return '';
    }

    protected function newEventId()
    {
        try {
            $suffix = bin2hex(random_bytes(3));
        } catch (Throwable $t) {
            $suffix = substr(md5(uniqid('', true)), 0, 6);
        }

        return 'evt-' . gmdate('YmdHis') . '-' . $suffix;
    }

    protected function extractTicketRef($object, $data)
    {
        $candidates = array();

        $ticket = $this->extractTicketObject($object, $data);
        if ($ticket) {
            $candidates[] = $this->callMethodIfExists($ticket, 'getNumber');
            $candidates[] = $this->callMethodIfExists($ticket, 'getId');
            $candidates[] = $this->readPropertyIfExists($ticket, 'number');
            $candidates[] = $this->readPropertyIfExists($ticket, 'ticket_id');
            $candidates[] = $this->readPropertyIfExists($ticket, 'id');
        }

        $candidates[] = $this->callMethodIfExists($object, 'getNumber');
        $candidates[] = $this->callMethodIfExists($object, 'getTicketNumber');
        $candidates[] = $this->readPropertyIfExists($object, 'ticket_id');

        if (is_array($data)) {
            $candidates[] = isset($data['ticket_number']) ? $data['ticket_number'] : null;
            $candidates[] = isset($data['ticket_id']) ? $data['ticket_id'] : null;
            $candidates[] = isset($data['ticketRef']) ? $data['ticketRef'] : null;
        }

        foreach ($candidates as $value) {
            $ref = trim((string)$value);
            if ($ref !== '') {
                return $ref;
            }
        }

        return '';
    }

    protected function extractBridgeId($object, $data)
    {
        $texts = array();

        $ticket = $this->extractTicketObject($object, $data);
        if ($ticket) {
            $texts[] = (string)$this->callMethodIfExists($ticket, 'getSubject');
            $texts[] = (string)$this->callMethodIfExists($ticket, 'getName');
            $texts = array_merge($texts, $this->extractThreadTexts($ticket));
        }

        $texts[] = $this->extractText($object, $data);

        if (is_array($data)) {
            foreach (array('bridgeId', 'bridge_id', 'message', 'body', 'title', 'subject') as $k) {
                if (isset($data[$k]) && is_scalar($data[$k])) {
                    $texts[] = (string)$data[$k];
                }
            }
        }

        foreach ($texts as $text) {
            if (!is_string($text) || $text === '') {
                continue;
            }
            if (preg_match('/BRG-[0-9]{14}-[0-9]{3}/', $text, $m) === 1) {
                return $m[0];
            }
        }

        return '';
    }

    protected function extractThreadTexts($ticket)
    {
        $texts = array();

        $thread = $this->callMethodIfExists($ticket, 'getThread');
        if (!is_object($thread)) {
            return $texts;
        }

        $lastMessage = $this->callMethodIfExists($thread, 'getLastMessage');
        if (is_object($lastMessage)) {
            $texts[] = (string)$this->callMethodIfExists($lastMessage, 'getTitle');
            $texts[] = (string)$this->callMethodIfExists($lastMessage, 'getSubject');
            $body = $this->callMethodIfExists($lastMessage, 'getBody');
            if ($body !== null) {
                $texts[] = trim((string)$body);
            }
        }

        $entries = $this->callMethodIfExists($thread, 'getEntries');
        if (is_object($entries)) {
            $count = 0;
            foreach ($entries as $entry) {
                if (!is_object($entry)) {
                    continue;
                }

                $texts[] = (string)$this->callMethodIfExists($entry, 'getTitle');
                $texts[] = (string)$this->callMethodIfExists($entry, 'getSubject');
                $entryBody = $this->callMethodIfExists($entry, 'getBody');
                if ($entryBody !== null) {
                    $texts[] = trim((string)$entryBody);
                }

                $count++;
                if ($count >= 4) {
                    break;
                }
            }
        }

        return $texts;
    }

    protected function extractText($object, $data)
    {
        $parts = array();

        $parts[] = $this->callMethodIfExists($object, 'getBody');
        $parts[] = $this->callMethodIfExists($object, 'getTitle');
        $parts[] = $this->callMethodIfExists($object, 'getSubject');
        $parts[] = $this->readPropertyIfExists($object, 'body');
        $parts[] = $this->readPropertyIfExists($object, 'title');
        $parts[] = $this->readPropertyIfExists($object, 'subject');

        if (is_array($data)) {
            foreach (array('body', 'title', 'subject', 'text', 'message') as $k) {
                if (isset($data[$k]) && is_scalar($data[$k])) {
                    $parts[] = $data[$k];
                }
            }
        }

        foreach ($parts as $part) {
            $value = trim((string)$part);
            if ($value !== '') {
                return $value;
            }
        }

        return '';
    }

    protected function extractTicketObject($object, $data)
    {
        if (is_object($object)) {
            if ($this->isTicketLikeObject($object)) {
                return $object;
            }

            $candidate = $this->callMethodIfExists($object, 'getTicket');
            if ($this->isTicketLikeObject($candidate)) {
                return $candidate;
            }

            $thread = $this->callMethodIfExists($object, 'getThread');
            if (is_object($thread)) {
                $threadObject = $this->callMethodIfExists($thread, 'getObject');
                if ($this->isTicketLikeObject($threadObject)) {
                    return $threadObject;
                }
            }
        }

        if (is_array($data)) {
            foreach (array('ticket', 'object') as $key) {
                if (isset($data[$key]) && $this->isTicketLikeObject($data[$key])) {
                    return $data[$key];
                }
            }
        }

        return null;
    }

    protected function callMethodIfExists($object, $method)
    {
        if (is_object($object) && method_exists($object, $method)) {
            try {
                return $object->$method();
            } catch (Throwable $t) {
                return null;
            }
        }

        return null;
    }

    protected function readPropertyIfExists($object, $property)
    {
        if (is_object($object) && isset($object->$property)) {
            return $object->$property;
        }

        return null;
    }
}
