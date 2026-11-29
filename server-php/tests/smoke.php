<?php
/*
 * Смоук-тест PHP-сервера «Пинатора». Повторяет проверки backend/tests/test_api.py.
 * Запуск (нужны php-cli и php-sqlite3):  php tests/smoke.php
 * Скрипт сам поднимает `php -S` на свободном порту с временной базой и настройками.
 *
 * Проверка на MySQL (тестовая база будет очищена!):
 *   PINATOR_TEST_MYSQL='host=127.0.0.1;dbname=pinator_test;user=pt;password=secret' php tests/smoke.php
 */

declare(strict_types=1);

$root = dirname(__DIR__);
require $root . '/src/db.php';
$seed = require $root . '/src/seed_quotes.php';

$failures = 0;
$checks = 0;
function check(bool $ok, string $what): void
{
    global $failures, $checks;
    $checks++;
    if ($ok) {
        echo "  ok  $what\n";
    } else {
        $failures++;
        echo "  FAIL $what\n";
    }
}

final class Server
{
    public string $base;
    private $proc;
    public string $dir;

    public function __construct(string $root, array $config)
    {
        $this->dir = sys_get_temp_dir() . '/pinator-smoke-' . bin2hex(random_bytes(4));
        mkdir($this->dir . '/data', 0700, true);
        $config['DB_PATH'] = $this->dir . '/data/pinator.sqlite';
        $mysql = getenv('PINATOR_TEST_MYSQL');
        if ($mysql) {
            parse_str(str_replace(';', '&', $mysql), $m);
            $config += ['DB_DRIVER' => 'mysql'];
            $config['DB_DRIVER'] = 'mysql';
            $config['DB_HOST'] = $m['host'] ?? '127.0.0.1';
            $config['DB_PORT'] = (int)($m['port'] ?? 3306);
            $config['DB_NAME'] = $m['dbname'] ?? '';
            $config['DB_USER'] = $m['user'] ?? '';
            $config['DB_PASSWORD'] = $m['password'] ?? '';
            $pdo = new PDO("mysql:host={$config['DB_HOST']};port={$config['DB_PORT']};dbname={$config['DB_NAME']};charset=utf8mb4", $config['DB_USER'], $config['DB_PASSWORD']);
            foreach (['reports', 'daily_assignments', 'quotes', 'support_methods', 'support_settings', 'rate_hits'] as $t) {
                $pdo->exec("DROP TABLE IF EXISTS $t");
            }
        }
        file_put_contents($this->dir . '/config.php', '<?php return ' . var_export($config, true) . ';');
        $sock = stream_socket_server('tcp://127.0.0.1:0');
        $port = (int)substr(strrchr(stream_socket_get_name($sock, false), ':'), 1);
        fclose($sock);
        $this->base = "http://127.0.0.1:$port";
        $env = array_merge(getenv(), ['PINATOR_CONFIG' => $this->dir . '/config.php']);
        $cmd = [PHP_BINARY, '-S', "127.0.0.1:$port", $root . '/index.php'];
        $this->proc = proc_open($cmd, [0 => ['pipe', 'r'], 1 => ['file', $this->dir . '/server.log', 'a'], 2 => ['file', $this->dir . '/server.log', 'a']], $pipes, $root, $env);
        for ($i = 0; $i < 50; $i++) {
            if (@fsockopen('127.0.0.1', $port)) {
                return;
            }
            usleep(100000);
        }
        throw new RuntimeException('php -S не запустился');
    }

    public function __destruct()
    {
        if (is_resource($this->proc)) {
            proc_terminate($this->proc);
            proc_close($this->proc);
        }
    }
}

final class Client
{
    private array $cookies = [];

    public function __construct(private string $base)
    {
    }

    /** @return array{status:int, headers:array<string,string>, body:string} */
    public function request(string $method, string $path, ?array $json = null, ?array $form = null, ?string $rawBody = null, ?string $contentType = null): array
    {
        $headers = [];
        $content = null;
        if ($json !== null) {
            $content = json_encode($json, JSON_UNESCAPED_UNICODE);
            $headers[] = 'Content-Type: application/json';
        } elseif ($form !== null) {
            $content = http_build_query($form);
            $headers[] = 'Content-Type: application/x-www-form-urlencoded';
        } elseif ($rawBody !== null) {
            $content = $rawBody;
            $headers[] = 'Content-Type: ' . ($contentType ?? 'application/octet-stream');
        }
        if ($this->cookies) {
            $pairs = [];
            foreach ($this->cookies as $k => $v) {
                $pairs[] = "$k=$v";
            }
            $headers[] = 'Cookie: ' . implode('; ', $pairs);
        }
        $opts = ['http' => [
            'method' => $method,
            'header' => implode("\r\n", $headers),
            'ignore_errors' => true,
            'follow_location' => 0,
            'timeout' => 15,
        ]];
        if ($content !== null) {
            $opts['http']['content'] = $content;
        }
        $body = (string)file_get_contents($this->base . $path, false, stream_context_create($opts));
        $status = 0;
        $out = [];
        foreach ($http_response_header ?? [] as $line) {
            if (preg_match('#^HTTP/\S+ (\d+)#', $line, $m)) {
                $status = (int)$m[1];
                $out = [];
                continue;
            }
            [$k, $v] = array_map('trim', explode(':', $line, 2) + [1 => '']);
            $out[strtolower($k)] = $v;
            if (strtolower($k) === 'set-cookie') {
                [$pair] = explode(';', $v, 2);
                [$ck, $cv] = explode('=', $pair, 2) + [1 => ''];
                $this->cookies[$ck] = $cv;
            }
        }
        return ['status' => $status, 'headers' => $out, 'body' => $body];
    }

    public function get(string $path): array { return $this->request('GET', $path); }
    public function postJson(string $path, array $json): array { return $this->request('POST', $path, $json); }
    public function postForm(string $path, array $form): array { return $this->request('POST', $path, null, $form); }
}

function body_json(array $r)
{
    return json_decode($r['body'], true);
}

function csrf_from(string $html): string
{
    if (!preg_match('/name="csrf_token" value="([^"]+)"/', $html, $m)) {
        throw new RuntimeException('csrf_token не найден: ' . substr($html, 0, 300));
    }
    return html_entity_decode($m[1]);
}

function login(Client $c, string $password = 'test-secret-9'): string
{
    $page = $c->get('/admin/login');
    $token = csrf_from($page['body']);
    $r = $c->postForm('/admin/login', ['password' => $password, 'csrf_token' => $token]);
    check($r['status'] === 303 && $r['headers']['location'] === '/admin', 'вход в админку → 303 /admin');
    return $token;
}

echo getenv('PINATOR_TEST_MYSQL') ? "База: MySQL\n" : "База: SQLite\n";
$baseConfig = [
    'ADMIN_PASSWORD' => 'test-secret-9',
    'SESSION_SECRET' => 'test-session-secret-value-0123456789',
    'SUPPORT_EMAIL' => 'owner@example.org',
    'SUBMISSIONS_PER_HOUR' => 8,
    'DB_DRIVER' => 'sqlite',
];

$today = today_utc();
$BODO = $seed[0][0];
$NIGHT = $seed[1][0];
$CERVANTES = $seed[2][0];

echo "Ротация\n";
check(day_number('2026-11-28') - day_number('2020-01-01') === 2523, '2026-11-28 − 2020-01-01 = 2523 дня');
check(rotation_index('2026-11-28', 10) === 3, 'rotation_index(2026-11-28, 10) = 3');
check(rotation_index('2020-01-01', 10) === 0, 'rotation_index(2020-01-01, 10) = 0');
check(rotation_index('2024-02-29', 7) === 1520 % 7, 'rotation_index(2024-02-29, 7)');
check(add_days('2024-02-28', 1) === '2024-02-29' && add_days('2024-03-01', -1) === '2024-02-29', 'арифметика дат с 29 февраля');

$server = new Server($root, $baseConfig);
$c = new Client($server->base);

echo "Здоровье и стартовый набор\n";
$r = $c->get('/api/health');
check($r['status'] === 200 && body_json($r) === ['ok' => true, 'approved' => count($seed)], 'GET /api/health → 36 одобренных');
check(($r['headers']['x-content-type-options'] ?? '') === 'nosniff' && ($r['headers']['x-frame-options'] ?? '') === 'DENY', 'заголовки безопасности');
$quotes = body_json($c->get('/api/v1/quotes'));
$byText = array_column($quotes, 'author', 'text');
check(count($quotes) === 36 && array_key_exists($BODO, $byText) && array_key_exists($NIGHT, $byText) && array_key_exists($CERVANTES, $byText), 'GET /api/v1/quotes содержит цитаты со скриншотов');
check($byText[$BODO] === 'Бодо Шефер' && $byText[$NIGHT] === null && $byText[$CERVANTES] === 'Miguel de Cervantes Saavedra', 'авторы и null без автора');
check(!array_filter($quotes, fn ($q) => array_keys($q) !== ['id', 'text', 'author']), 'у цитаты только id, text, author');

echo "Синхронизация дней\n";
$first = $c->get('/api/v1/sync?date=' . $today);
$body = body_json($first);
check($first['status'] === 200 && $body['date'] === $today && $body['quotes'], 'GET /api/v1/sync сегодня → 200');
$todayItem = array_values(array_filter($body['assignments'], fn ($a) => $a['date'] === $today))[0] ?? null;
check($todayItem !== null && array_keys($todayItem) === ['date', 'quote'], 'в assignments есть сегодняшний день {date, quote}');
$ids = array_column($quotes, 'id');
$expected = $ids[rotation_index($today, count($ids))];
check($todayItem['quote']['id'] === $expected, 'цитата дня совпадает с офлайн-формулой iOS');
$again = body_json($c->get('/api/v1/sync?date=' . $today));
check($again['assignments'] === $body['assignments'], 'повторный sync стабилен');
$later = add_days($today, 2);
$filled = body_json($c->get('/api/v1/sync?date=' . $later));
$dates = array_column($filled['assignments'], 'date');
check(in_array($today, $dates, true) && in_array(add_days($today, 1), $dates, true) && in_array($later, $dates, true), 'пропуски до послезавтра заполняются');
$kept = array_values(array_filter(body_json($c->get('/api/v1/sync?date=' . $today))['assignments'], fn ($a) => $a['date'] === $today))[0];
check($kept === $todayItem, 'сегодняшний день не пересчитался');
check($c->get('/api/v1/sync?date=' . add_days($today, 30))['status'] === 422, 'дата через месяц → 422');
check($c->get('/api/v1/sync?date=2026-13-40')['status'] === 422, 'несуществующая дата → 422');
$bad = $c->get('/api/v1/sync?date=28.11.2026');
check($bad['status'] === 422 && body_json($bad)['detail'] === 'Некорректная дата.', 'дата не в ISO → 422 «Некорректная дата.»');
check($c->get('/api/v1/sync')['status'] === 422, 'sync без даты → 422');
check($c->get('/api/v1/sync?date=' . add_days($today, -1))['status'] === 200, 'вчера → 200');

echo "Отправка цитат и модерация\n";
$short = $c->postJson('/api/v1/submissions', ['text' => 'коротко']);
check($short['status'] === 422 && str_contains(body_json($short)['detail'], '10'), 'короткий текст → 422 с подсказкой');
check($c->postJson('/api/v1/submissions', ['author' => 'x'])['status'] === 422, 'без текста → 422');
check($c->request('POST', '/api/v1/submissions', null, null, 'не json', 'application/json')['status'] === 422, 'битый JSON → 422');
$created = $c->postJson('/api/v1/submissions', ['text' => 'Своя мысль, которой ещё рано к читателям.', 'author' => '  ']);
$payload = body_json($created);
check($created['status'] === 201 && $payload['status'] === 'pending' && is_int($payload['id']), 'POST /api/v1/submissions → 201 pending');
$pendingId = $payload['id'];
check(!in_array($pendingId, array_column(body_json($c->get('/api/v1/quotes')), 'id'), true), 'pending не виден в /api/v1/quotes');
$synced = body_json($c->get('/api/v1/sync?date=' . $today));
check(!in_array($pendingId, array_column($synced['quotes'], 'id'), true), 'pending не виден в sync');
$dup = $c->postJson('/api/v1/submissions', ['text' => '  Своя   мысль, которой ещё рано к читателям. ']);
check($dup['status'] === 409, 'дубль с другими пробелами → 409');
$dupCase = $c->postJson('/api/v1/submissions', ['text' => 'СВОЯ мысль, которой ещё рано к читателям.']);
check($dupCase['status'] === 409, 'дубль в другом регистре (кириллица) → 409');

$anon = new Client($server->base);
$blocked = $anon->postForm("/admin/quotes/$pendingId/approve", ['csrf_token' => 'no']);
check($blocked['status'] === 303 && $blocked['headers']['location'] === '/admin/login', 'без входа → 303 /admin/login');
check($anon->get('/admin')['status'] === 303, 'GET /admin без входа → 303');
check($anon->get('/admin/export.json')['status'] === 303, 'экспорт без входа → 303');

$admin = new Client($server->base);
$token = login($admin);
$approved = $admin->postForm("/admin/quotes/$pendingId/approve", ['csrf_token' => $token]);
check($approved['status'] === 303 && in_array($pendingId, array_column(body_json($c->get('/api/v1/quotes')), 'id'), true), 'одобренная цитата попадает в выдачу');

echo "Пароль и CSRF\n";
$other = new Client($server->base);
$page = $other->get('/admin/login');
$bad = $other->postForm('/admin/login', ['password' => 'not-the-password', 'csrf_token' => csrf_from($page['body'])]);
check($bad['status'] === 401 && str_contains($bad['body'], 'Неверный пароль'), 'неверный пароль → 401');
check($other->postForm('/admin/login', ['password' => 'test-secret-9', 'csrf_token' => 'wrong'])['status'] === 400, 'вход без CSRF → 400');
check($admin->postForm('/admin/quotes/1/reject', ['csrf_token' => 'wrong-token'])['status'] === 400, 'действие с чужим CSRF → 400');

echo "Снятие цитаты с сегодняшнего дня\n";
$sync = body_json($c->get('/api/v1/sync?date=' . $today));
$current = array_values(array_filter($sync['assignments'], fn ($a) => $a['date'] === $today))[0]['quote']['id'];
$rej = $admin->postForm("/admin/quotes/$current/reject", ['csrf_token' => $token]);
check($rej['status'] === 303, 'отклонение → 303');
$after = body_json($c->get('/api/v1/sync?date=' . $today));
$newId = array_values(array_filter($after['assignments'], fn ($a) => $a['date'] === $today))[0]['quote']['id'];
check($newId !== $current && !in_array($current, array_column($after['quotes'], 'id'), true), 'сегодня выдаётся другая цитата');

echo "Владелец добавляет и правит\n";
$added = $admin->postForm('/admin/quotes', ['csrf_token' => $token, 'text' => 'Текст, который владелец публикует сам, без очереди.', 'author' => 'Тайская пословица']);
check($added['status'] === 303 && str_ends_with($added['headers']['location'], 'msg=added'), 'добавление → 303 msg=added');
$own = array_values(array_filter(body_json($c->get('/api/v1/quotes')), fn ($q) => str_starts_with($q['text'], 'Текст, который владелец')))[0];
check($own['author'] === 'Тайская пословица', 'добавленная цитата сразу в ротации');
check($admin->get('/admin/quotes/' . $own['id'])['status'] === 200, 'страница правки открывается');
$edited = $admin->postForm('/admin/quotes/' . $own['id'], ['csrf_token' => $token, 'text' => 'Текст, который владелец чуть поправил после публикации.', 'author' => 'Тайская пословица']);
check($edited['status'] === 303 && in_array('Текст, который владелец чуть поправил после публикации.', array_column(body_json($c->get('/api/v1/quotes')), 'text'), true), 'правка сохраняется');
check(str_ends_with($admin->postForm('/admin/quotes', ['csrf_token' => $token, 'text' => 'коротко'])['headers']['location'], 'msg=invalid'), 'короткая цитата из админки → msg=invalid');
check(str_ends_with($admin->postForm('/admin/quotes', ['csrf_token' => $token, 'text' => $BODO])['headers']['location'], 'msg=duplicate'), 'дубль из админки → msg=duplicate');
$assigned = array_values(array_filter(body_json($c->get('/api/v1/sync?date=' . $today))['assignments'], fn ($a) => $a['date'] === $today))[0]['quote']['id'];
$del = $admin->postForm("/admin/quotes/$assigned/delete", ['csrf_token' => $token]);
check(str_ends_with($del['headers']['location'], 'msg=blocked'), 'нельзя удалить цитату, стоящую на дне');
$tmp = body_json($c->postJson('/api/v1/submissions', ['text' => 'Временная мысль, которую владелец удалит.']))['id'];
$admin->postForm("/admin/quotes/$tmp/reject", ['csrf_token' => $token]);
$del2 = $admin->postForm("/admin/quotes/$tmp/delete", ['csrf_token' => $token]);
check(str_ends_with($del2['headers']['location'], 'msg=deleted'), 'отклонённую цитату можно удалить');
check(str_ends_with($admin->postForm('/admin/quotes/999999/approve', ['csrf_token' => $token])['headers']['location'], 'msg=missing'), 'нет цитаты → msg=missing');

echo "Жалобы и экранирование HTML\n";
$nasty = '<script>alert(1)</script> это не должно исполниться';
check($c->postJson('/api/v1/submissions', ['text' => $nasty])['status'] === 201, 'цитата с <script> принята в очередь');
$pending = $admin->get('/admin?status=pending')['body'];
check(!str_contains($pending, '<script>alert') && str_contains($pending, '&lt;script&gt;'), 'в админке текст экранирован');
check($c->postJson('/api/v1/reports', ['quote_id' => 999999, 'reason' => 'spam'])['status'] === 404, 'жалоба на несуществующую → 404');
$rep = $c->postJson('/api/v1/reports', ['quote_id' => 1, 'reason' => 'offensive']);
check($rep['status'] === 201 && body_json($rep) === ['ok' => true], 'POST /api/v1/reports → 201 {"ok":true}');
check($c->postJson('/api/v1/reports', ['quote_id' => 1, 'reason' => 'whatever'])['status'] === 422, 'неизвестная причина → 422');
check($c->postJson('/api/v1/reports', ['reason' => 'spam'])['status'] === 422, 'жалоба без quote_id → 422');
check(str_contains($admin->get('/admin?status=approved')['body'], 'Жалобы:'), 'жалоба видна в админке');

echo "Поддержка проекта\n";
$sup = body_json($c->get('/api/v1/support'));
check(str_contains($sup['intro'], 'читателей') && $sup['methods'][0]['title'] === SUPPORT_EXAMPLE_TITLE, 'GET /api/v1/support отдаёт пример');
check(array_keys($sup['methods'][0]) === ['id', 'title', 'description', 'url', 'copy_value'], 'поля способа: id, title, description, url, copy_value');
check($admin->get('/admin/support')['status'] === 200, 'страница поддержки в админке');
$admin->postForm('/admin/support/intro', ['csrf_token' => $token, 'intro' => "Новый текст\r\nпро поддержку"]);
check(body_json($c->get('/api/v1/support'))['intro'] === "Новый текст\nпро поддержку", 'вступление меняется');
check(str_ends_with($admin->postForm('/admin/support/methods', ['csrf_token' => $token, 'title' => 'Сайт', 'url' => 'javascript:alert(1)'])['headers']['location'], 'support-invalid'), 'ссылка не http(s) отклоняется');
$admin->postForm('/admin/support/methods', ['csrf_token' => $token, 'title' => '  Бусти  ', 'description' => 'Подписка', 'url' => 'https://boosty.to/pinator', 'copy_value' => '']);
$methods = body_json($c->get('/api/v1/support'))['methods'];
check(count($methods) === 2 && $methods[1]['title'] === 'Бусти' && $methods[1]['copy_value'] === null && $methods[1]['url'] === 'https://boosty.to/pinator', 'новый способ добавлен в конец, пустые поля → null');
$newId = $methods[1]['id'];
$admin->postForm("/admin/support/methods/$newId/move", ['csrf_token' => $token, 'direction' => 'up']);
check(body_json($c->get('/api/v1/support'))['methods'][0]['id'] === $newId, 'способ поднимается выше');
$admin->postForm("/admin/support/methods/$newId/toggle", ['csrf_token' => $token, 'enabled' => '0']);
check(!in_array($newId, array_column(body_json($c->get('/api/v1/support'))['methods'], 'id'), true), 'скрытый способ не виден приложению');
$admin->postForm("/admin/support/methods/$newId/toggle", ['csrf_token' => $token, 'enabled' => '1']);
$admin->postForm("/admin/support/methods/$newId", ['csrf_token' => $token, 'title' => 'Бусти', 'description' => '', 'url' => '', 'copy_value' => '2200 0000']);
$m = array_values(array_filter(body_json($c->get('/api/v1/support'))['methods'], fn ($x) => $x['id'] === $newId))[0];
check($m['url'] === null && $m['copy_value'] === '2200 0000' && $m['description'] === null, 'правка способа');
check(str_ends_with($admin->postForm('/admin/support/methods/99999', ['csrf_token' => $token, 'title' => 'x'])['headers']['location'], 'msg=missing'), 'правка несуществующего способа → missing');
$admin->postForm("/admin/support/methods/$newId/delete", ['csrf_token' => $token]);
check(count(body_json($c->get('/api/v1/support'))['methods']) === 1, 'способ удаляется');

echo "Резервная копия\n";
$exp = $admin->get('/admin/export.json');
$data = body_json($exp);
check($exp['status'] === 200 && str_contains($exp['headers']['content-disposition'] ?? '', 'pinator-export.json'), 'экспорт отдаётся файлом');
check(isset($data['quotes'], $data['assignments'], $data['reports'], $data['support']['methods']) && count($data['quotes']) >= 36, 'в экспорте все разделы');
$approvedBefore = body_json($c->get('/api/health'))['approved'];
$daysBefore = count($data['assignments']);
// Импорт: multipart вручную.
$boundary = 'pinatorboundary' . bin2hex(random_bytes(4));
$mp = "--$boundary\r\nContent-Disposition: form-data; name=\"csrf_token\"\r\n\r\n$token\r\n"
    . "--$boundary\r\nContent-Disposition: form-data; name=\"backup\"; filename=\"b.json\"\r\nContent-Type: application/json\r\n\r\n" . $exp['body'] . "\r\n--$boundary--\r\n";
$admin->postJson('/api/v1/submissions', ['text' => 'Цитата, которая исчезнет после восстановления.']);
$imp = $admin->request('POST', '/admin/import', null, null, $mp, "multipart/form-data; boundary=$boundary");
check($imp['status'] === 303 && str_ends_with($imp['headers']['location'], 'msg=imported'), 'импорт → msg=imported');
$data2 = body_json($admin->get('/admin/export.json'));
check($data2['quotes'] === $data['quotes'] && count($data2['assignments']) === $daysBefore && $data2['support']['methods'] === $data['support']['methods'], 'после импорта данные совпадают с копией');
check(body_json($c->get('/api/health'))['approved'] === $approvedBefore, 'число одобренных восстановлено');

echo "Страницы и маршруты\n";
foreach (['/' => 'Пинатор', '/privacy' => 'Конфиденциальность', '/support' => 'Поддержка'] as $p => $needle) {
    $r = $c->get($p);
    check($r['status'] === 200 && str_contains($r['body'], $needle) && str_contains($r['body'], 'owner@example.org') === ($p !== '/'), "GET $p");
}
check(trim($c->get('/robots.txt')['body']) === "User-agent: *\nDisallow: /admin", 'robots.txt');
$nf = $c->get('/nope');
check($nf['status'] === 404 && body_json($nf) === ['detail' => 'Not Found'], 'неизвестный адрес → 404 {"detail":"Not Found"}');
check($c->postJson('/api/v1/sync', [])['status'] === 405, 'неверный метод → 405');
check($c->get('/index.php/api/health')['status'] === 200, 'работает и без mod_rewrite через /index.php/...');
$out = $admin->postForm('/admin/logout', ['csrf_token' => $token]);
check($out['status'] === 303 && $admin->get('/admin')['status'] === 303, 'выход из админки');

unset($server);

echo "Лимит отправок\n";
$limited = new Server($root, ['SUBMISSIONS_PER_HOUR' => 2] + $baseConfig);
$lc = new Client($limited->base);
check($lc->postJson('/api/v1/submissions', ['text' => 'Отдельная мысль номер 0 для проверки лимита.'])['status'] === 201
    && $lc->postJson('/api/v1/submissions', ['text' => 'Отдельная мысль номер 1 для проверки лимита.'])['status'] === 201, 'две отправки проходят');
$over = $lc->postJson('/api/v1/submissions', ['text' => 'Третья мысль уже не должна пройти в этот час.']);
check($over['status'] === 429 && str_contains(body_json($over)['detail'], 'час'), 'третья → 429');
unset($limited);

echo "Шаблонный пароль\n";
$weak = new Server($root, ['ADMIN_PASSWORD' => 'change-me'] + $baseConfig);
$wc = new Client($weak->base);
$page = $wc->get('/admin/login');
check($page['status'] === 503 && str_contains($page['body'], 'ADMIN_PASSWORD') && !str_contains($page['body'], 'name="password"'), 'с шаблонным паролем админка не открывается');
$wc->get('/'); // страница выдаёт CSRF-токен в сессию
$tok = csrf_from($wc->get('/admin/login')['body'] . '<input name="csrf_token" value="x">');
$try = $wc->postForm('/admin/login', ['password' => 'change-me', 'csrf_token' => $tok]);
check(in_array($try['status'], [400, 503], true) && !isset($try['headers']['location']), 'и войти с ним нельзя');
check($wc->get('/api/health')['status'] === 200, 'API при этом работает');
unset($weak);

echo "Пароль-хэш\n";
$hashed = new Server($root, ['ADMIN_PASSWORD' => password_hash('very-secret-pass', PASSWORD_DEFAULT)] + $baseConfig);
login(new Client($hashed->base), 'very-secret-pass');
unset($hashed);

echo "\n$checks проверок, ошибок: $failures\n";
exit($failures === 0 ? 0 : 1);
