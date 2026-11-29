<?php
/*
 * HTTP API для приложения и веб-модерация для владельца.
 * Пути, JSON и коды ответов совпадают с backend/app/main.py (FastAPI).
 */

declare(strict_types=1);

require_once __DIR__ . '/db.php';

const WEAK_PASSWORDS = ['', 'change-me', 'changeme', 'pinator', 'pinator-dev', 'admin', 'password', 'secret'];
const SOURCE_LABEL = ['seed' => 'стартовый набор', 'owner' => 'добавлена вами', 'user' => 'от читателя'];
const REASON_LABEL = ['offensive' => 'оскорбление', 'spam' => 'спам', 'other' => 'другое'];
const MESSAGES = [
    'approved' => 'Цитата одобрена и может попасть в дневную выдачу.',
    'rejected' => 'Цитата снята. Сегодня и завтра она больше не выбирается.',
    'saved' => 'Текст сохранён.',
    'added' => 'Цитата сразу добавлена в ротацию.',
    'deleted' => 'Цитата удалена.',
    'blocked' => 'Нельзя удалить цитату, которая уже стоит на каком-то дне. Снимите её с ротации или поправьте текст.',
    'missing' => 'Цитата не найдена.',
    'duplicate' => 'Такая цитата уже есть.',
    'invalid' => 'Проверьте текст: от 10 до 800 символов, автор — до 80.',
    'support-saved' => 'Текст поддержки сохранён.',
    'support-added' => 'Способ поддержки добавлен.',
    'support-updated' => 'Способ поддержки сохранён.',
    'support-deleted' => 'Способ поддержки удалён.',
    'support-invalid' => 'Нужно название до 80 символов. Ссылка, если она есть, начинается с https://.',
    'imported' => 'Резервная копия загружена.',
    'import-failed' => 'Не удалось прочитать файл резервной копии. Нужен JSON, скачанный из этой админки.',
];
const FIELDS_ERROR = 'Проверьте поля: нужен текст цитаты.';

final class HttpError extends RuntimeException
{
    public function __construct(public int $status, public string $detail)
    {
        parent::__construct($detail, $status);
    }
}

final class App
{
    private ?Store $store = null;
    private string $base = '';
    private string $method = 'GET';
    private string $path = '/';

    public function __construct(private array $config)
    {
    }

    // ---------- окружение ----------

    public function db(): Store
    {
        return $this->store ??= new Store($this->config);
    }

    public function url(string $path): string
    {
        return $this->base . $path;
    }

    private function supportEmail(): string
    {
        return trim((string)($this->config['SUPPORT_EMAIL'] ?? ''));
    }

    private function clientIp(): string
    {
        if (!empty($this->config['TRUST_PROXY'])) {
            $fwd = (string)($_SERVER['HTTP_X_FORWARDED_FOR'] ?? '');
            if ($fwd !== '') {
                $ip = trim(explode(',', $fwd)[0]);
                return $ip !== '' ? $ip : 'unknown';
            }
        }
        return (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown');
    }

    /** IP в базу попадает только как хэш с секретом и стирается через пару часов. */
    private function ipKey(string $prefix): string
    {
        $secret = (string)($this->config['SESSION_SECRET'] ?? '');
        return $prefix . ':' . substr(hash_hmac('sha256', $this->clientIp(), $secret), 0, 32);
    }

    private function adminProblem(): ?string
    {
        $password = (string)($this->config['ADMIN_PASSWORD'] ?? '');
        $secret = (string)($this->config['SESSION_SECRET'] ?? '');
        $hashed = self::isHash($password);
        if (!$hashed && (str_len($password) < 10 || in_array(str_lower($password), WEAK_PASSWORDS, true))) {
            return 'В config.php задайте ADMIN_PASSWORD длиной от 10 символов и не используйте шаблонный пароль вроде change-me или pinator-dev.';
        }
        if (strlen($secret) < 24 || str_starts_with($secret, 'dev-') || str_starts_with($secret, 'change-me')) {
            return 'В config.php задайте SESSION_SECRET — случайную строку от 24 символов.';
        }
        return null;
    }

    private static function isHash(string $value): bool
    {
        return str_starts_with($value, '$2y$') || str_starts_with($value, '$argon2');
    }

    private function passwordOk(string $given): bool
    {
        $stored = (string)($this->config['ADMIN_PASSWORD'] ?? '');
        if (self::isHash($stored)) {
            return password_verify($given, $stored);
        }
        return hash_equals($stored, $given);
    }

    // ---------- сессия и CSRF ----------

    private function startSession(): void
    {
        if (session_status() === PHP_SESSION_ACTIVE) {
            return;
        }
        $https = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
            || (($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '') === 'https');
        $dir = dirname((string)($this->config['DB_PATH'] ?? (dirname(__DIR__) . '/data/x'))) . '/sessions';
        if ((is_dir($dir) || @mkdir($dir, 0700, true)) && is_writable($dir)) {
            session_save_path($dir);
        }
        ini_set('session.gc_maxlifetime', (string)(14 * 24 * 3600));
        ini_set('session.use_strict_mode', '1');
        session_name('pinator_session');
        session_set_cookie_params([
            'lifetime' => 14 * 24 * 3600,
            'path' => $this->base === '' ? '/' : $this->base . '/',
            'secure' => $https,
            'httponly' => true,
            'samesite' => 'Lax',
        ]);
        session_start();
    }

    private function csrfToken(): string
    {
        $this->startSession();
        $token = $_SESSION['csrf'] ?? null;
        if (!is_string($token) || strlen($token) < 16) {
            $token = rtrim(strtr(base64_encode(random_bytes(32)), '+/', '-_'), '=');
            $_SESSION['csrf'] = $token;
        }
        return $token;
    }

    private function checkCsrf(): void
    {
        $this->startSession();
        $expected = $_SESSION['csrf'] ?? '';
        $given = $_POST['csrf_token'] ?? '';
        if (!is_string($expected) || $expected === '' || !is_string($given) || !hash_equals($expected, $given)) {
            throw new HttpError(400, 'Сессия устарела. Обновите страницу и войдите снова.');
        }
    }

    private function loggedIn(): bool
    {
        $this->startSession();
        return !empty($_SESSION['admin']) && $this->adminProblem() === null;
    }

    private function requireAdmin(): void
    {
        if (!$this->loggedIn()) {
            throw new HttpError(401, 'Нужно войти.');
        }
    }

    // ---------- ответы ----------

    private function securityHeaders(): void
    {
        header('X-Content-Type-Options: nosniff');
        header('Referrer-Policy: no-referrer');
        header('X-Frame-Options: DENY');
    }

    public static function jsonEncode($payload): string
    {
        return json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
    }

    private function json($payload, int $status = 200, array $headers = []): void
    {
        http_response_code($status);
        header('Content-Type: application/json');
        foreach ($headers as $h) {
            header($h);
        }
        echo self::jsonEncode($payload);
    }

    private function redirect(string $to): void
    {
        http_response_code(303);
        header('Location: ' . $this->url($to));
    }

    private function render(string $name, array $context = [], int $status = 200): void
    {
        $context['csrf_token'] = $this->csrfToken();
        $context['app'] = $this;
        http_response_code($status);
        header('Content-Type: text/html; charset=utf-8');
        echo render_template($name, $context);
    }

    /** Тело запроса как JSON-объект, иначе 422 как у FastAPI. */
    private function jsonBody(): array
    {
        $raw = file_get_contents('php://input');
        try {
            $data = json_decode((string)$raw, true, 64, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new HttpError(422, FIELDS_ERROR);
        }
        if (!is_array($data) || array_is_list($data) && $data !== []) {
            throw new HttpError(422, FIELDS_ERROR);
        }
        return $data;
    }

    private function form(string $key, ?string $default = null): string
    {
        $value = $_POST[$key] ?? $default;
        if (!is_string($value)) {
            throw new HttpError(422, FIELDS_ERROR);
        }
        return $value;
    }

    // ---------- проверка текстов ----------

    public static function cleanAuthor(?string $value): ?string
    {
        if ($value === null) {
            return null;
        }
        $author = squash_spaces($value);
        return $author === '' ? null : $author;
    }

    public static function cleanText(string $value): string
    {
        $compact = [];
        $blank = false;
        foreach (explode("\n", str_replace("\r\n", "\n", $value)) as $line) {
            $line = squash_spaces($line);
            if ($line === '') {
                if ($compact && !$blank) {
                    $compact[] = '';
                }
                $blank = true;
                continue;
            }
            $blank = false;
            $compact[] = $line;
        }
        return trim(implode("\n", $compact));
    }

    /** @return array{0:string,1:?string} */
    public static function validateQuote(string $text, ?string $author): array
    {
        $text = self::cleanText($text);
        $author = self::cleanAuthor($author);
        if (str_len($text) < 10) {
            throw new HttpError(422, 'Напишите цитату целиком — хотя бы 10 символов.');
        }
        if (str_len($text) > 800) {
            throw new HttpError(422, 'Слишком длинный текст. Уложитесь в 800 символов.');
        }
        if ($author !== null && str_len($author) > 80) {
            throw new HttpError(422, 'Имя автора слишком длинное.');
        }
        return [$text, $author];
    }

    public static function cleanSupportFields(string $title, string $description, string $url, string $copy): ?array
    {
        $name = squash_spaces($title);
        if ($name === '' || str_len($name) > 80) {
            return null;
        }
        $about = blank_to_none($description);
        if ($about !== null && str_len($about) > 500) {
            return null;
        }
        $link = blank_to_none($url);
        if ($link !== null) {
            $parts = parse_url($link);
            $scheme = strtolower((string)($parts['scheme'] ?? ''));
            if (!in_array($scheme, ['http', 'https'], true) || empty($parts['host'])) {
                return null;
            }
        }
        $value = blank_to_none($copy);
        if ($value !== null && str_len($value) > 160) {
            return null;
        }
        return ['title' => $name, 'description' => $about, 'url' => $link, 'copy_value' => $value];
    }

    // ---------- маршрутизация ----------

    public function handle(): void
    {
        $this->method = strtoupper((string)($_SERVER['REQUEST_METHOD'] ?? 'GET'));
        $this->base = $this->detectBase();
        $path = (string)parse_url((string)($_SERVER['REQUEST_URI'] ?? '/'), PHP_URL_PATH);
        $path = rawurldecode($path);
        if ($this->base !== '' && str_starts_with($path, $this->base)) {
            $path = substr($path, strlen($this->base));
        }
        if (str_starts_with($path, '/index.php')) {
            $path = substr($path, strlen('/index.php'));
        }
        $this->path = $path === '' ? '/' : $path;
        $this->securityHeaders();

        try {
            $this->dispatch();
        } catch (HttpError $e) {
            if ($e->status === 401 && str_starts_with($this->path, '/admin')) {
                $this->redirect('/admin/login');
                return;
            }
            if (str_starts_with($this->path, '/admin') && $e->status === 400) {
                http_response_code(400);
                header('Content-Type: text/html; charset=utf-8');
                echo render_template('error.php', ['app' => $this, 'message' => $e->detail]);
                return;
            }
            $this->json(['detail' => $e->detail], $e->status);
        } catch (Throwable $e) {
            error_log('pinator: ' . $e);
            $this->json(['detail' => 'Internal Server Error'], 500);
        }
    }

    private function detectBase(): string
    {
        if (isset($this->config['BASE_PATH']) && is_string($this->config['BASE_PATH'])) {
            return rtrim($this->config['BASE_PATH'], '/');
        }
        if (PHP_SAPI === 'cli-server') {
            return '';
        }
        $script = (string)($_SERVER['SCRIPT_NAME'] ?? '');
        $dir = str_replace('\\', '/', dirname($script));
        return ($dir === '/' || $dir === '.') ? '' : rtrim($dir, '/');
    }

    private function dispatch(): void
    {
        $routes = [
            ['GET', '#^/api/health$#', 'health'],
            ['GET', '#^/api/v1/support$#', 'apiSupport'],
            ['GET', '#^/api/v1/quotes$#', 'apiQuotes'],
            ['GET', '#^/api/v1/sync$#', 'apiSync'],
            ['POST', '#^/api/v1/submissions$#', 'apiSubmit'],
            ['POST', '#^/api/v1/reports$#', 'apiReport'],
            ['GET', '#^/$#', 'home'],
            ['GET', '#^/privacy$#', 'privacy'],
            ['GET', '#^/support$#', 'support'],
            ['GET', '#^/robots\.txt$#', 'robots'],
            ['GET', '#^/admin/login$#', 'loginForm'],
            ['POST', '#^/admin/login$#', 'login'],
            ['POST', '#^/admin/logout$#', 'logout'],
            ['GET', '#^/admin$#', 'dashboard'],
            ['POST', '#^/admin/quotes$#', 'addQuote'],
            ['GET', '#^/admin/quotes/(\d+)$#', 'editForm'],
            ['POST', '#^/admin/quotes/(\d+)$#', 'editQuote'],
            ['POST', '#^/admin/quotes/(\d+)/approve$#', 'approve'],
            ['POST', '#^/admin/quotes/(\d+)/reject$#', 'reject'],
            ['POST', '#^/admin/quotes/(\d+)/delete$#', 'remove'],
            ['GET', '#^/admin/support$#', 'supportAdmin'],
            ['POST', '#^/admin/support/intro$#', 'saveSupportIntro'],
            ['POST', '#^/admin/support/methods$#', 'addSupportMethod'],
            ['POST', '#^/admin/support/methods/(\d+)$#', 'editSupportMethod'],
            ['POST', '#^/admin/support/methods/(\d+)/toggle$#', 'toggleSupportMethod'],
            ['POST', '#^/admin/support/methods/(\d+)/move$#', 'moveSupportMethod'],
            ['POST', '#^/admin/support/methods/(\d+)/delete$#', 'deleteSupportMethod'],
            ['GET', '#^/admin/export\.json$#', 'exportJson'],
            ['POST', '#^/admin/import$#', 'importJson'],
        ];
        $pathMatched = false;
        foreach ($routes as [$method, $pattern, $handler]) {
            if (!preg_match($pattern, $this->path, $m)) {
                continue;
            }
            $pathMatched = true;
            $allowed = $method === 'GET' ? ['GET', 'HEAD'] : [$method];
            if (!in_array($this->method, $allowed, true)) {
                continue;
            }
            $args = array_map('intval', array_slice($m, 1));
            $this->$handler(...$args);
            return;
        }
        if ($pathMatched) {
            throw new HttpError(405, 'Method Not Allowed');
        }
        throw new HttpError(404, 'Not Found');
    }

    // ---------- API для приложения ----------

    private function health(): void
    {
        $this->json(['ok' => true, 'approved' => $this->db()->counts()['approved']]);
    }

    private function apiSupport(): void
    {
        $this->json($this->db()->supportPublic());
    }

    private function apiQuotes(): void
    {
        $this->json($this->db()->fetchSync(today_utc())['quotes']);
    }

    private function apiSync(): void
    {
        $date = $_GET['date'] ?? null;
        if (!is_string($date)) {
            throw new HttpError(422, FIELDS_ERROR);
        }
        try {
            $day = parse_day($date);
        } catch (BadDay $e) {
            throw new HttpError(422, $e->getMessage());
        }
        $db = $this->db();
        try {
            $payload = $db->tx(function () use ($db, $day) {
                $db->ensureAssignments($day, today_utc());
                return $db->fetchSync($day);
            });
        } catch (LookupFailure $e) {
            throw new HttpError(503, $e->getMessage());
        } catch (BadDay $e) {
            throw new HttpError(422, $e->getMessage());
        }
        $this->json($payload);
    }

    private function apiSubmit(): void
    {
        $body = $this->jsonBody();
        $text = $body['text'] ?? null;
        $author = $body['author'] ?? null;
        if (!is_string($text) || str_len($text) < 1 || str_len($text) > 2000
            || ($author !== null && (!is_string($author) || str_len($author) > 200))) {
            throw new HttpError(422, FIELDS_ERROR);
        }
        $perHour = max(1, (int)($this->config['SUBMISSIONS_PER_HOUR'] ?? 8));
        $db = $this->db();
        if (!$db->allow($this->ipKey('sub'), $perHour, 3600)) {
            throw new HttpError(429, 'Слишком много отправок. Попробуйте через час.');
        }
        [$text, $author] = self::validateQuote($text, $author);
        $id = $db->tx(function () use ($db, $text, $author) {
            if ($db->findDuplicate($text) !== null) {
                throw new HttpError(409, 'Такая цитата уже есть и ждёт проверки или уже в ротации.');
            }
            return $db->insertQuote($text, $author, 'pending', 'user');
        });
        $this->json(['id' => $id, 'status' => 'pending'], 201);
    }

    private function apiReport(): void
    {
        $body = $this->jsonBody();
        $quoteId = $body['quote_id'] ?? null;
        $reason = $body['reason'] ?? null;
        if (is_string($quoteId) && preg_match('/^\s*-?\d+\s*$/', $quoteId)) {
            $quoteId = (int)$quoteId;
        }
        if (is_float($quoteId) && floor($quoteId) === $quoteId) {
            $quoteId = (int)$quoteId;
        }
        if (!is_int($quoteId) || !is_string($reason) || str_len($reason) < 1 || str_len($reason) > 40) {
            throw new HttpError(422, FIELDS_ERROR);
        }
        if (!array_key_exists($reason, REASON_LABEL)) {
            throw new HttpError(422, 'Неизвестная причина жалобы.');
        }
        $db = $this->db();
        if (!$db->allow($this->ipKey('rep'), 20, 3600)) {
            throw new HttpError(429, 'Слишком много жалоб. Попробуйте позже.');
        }
        $row = $db->quoteRow($quoteId);
        if ($row === null || $row['status'] !== 'approved') {
            throw new HttpError(404, 'Цитата не найдена.');
        }
        $db->addReport($quoteId, $reason);
        $this->json(['ok' => true], 201);
    }

    // ---------- публичные страницы ----------

    private function home(): void
    {
        $this->render('home.php', ['support_email' => $this->supportEmail()]);
    }

    private function privacy(): void
    {
        $this->render('privacy.php', ['support_email' => $this->supportEmail()]);
    }

    private function support(): void
    {
        $this->render('support.php', ['support_email' => $this->supportEmail()]);
    }

    private function robots(): void
    {
        header('Content-Type: text/plain; charset=utf-8');
        echo "User-agent: *\nDisallow: /admin\n";
    }

    // ---------- вход ----------

    private function loginForm(): void
    {
        $problem = $this->adminProblem();
        if ($problem !== null) {
            $this->render('setup.php', ['problem' => $problem], 503);
            return;
        }
        if ($this->loggedIn()) {
            $this->redirect('/admin');
            return;
        }
        $this->render('login.php', ['error' => null]);
    }

    private function login(): void
    {
        $this->checkCsrf();
        $problem = $this->adminProblem();
        if ($problem !== null) {
            $this->render('setup.php', ['problem' => $problem], 503);
            return;
        }
        if (!$this->db()->allow($this->ipKey('login'), 8, 15 * 60)) {
            $this->render('login.php', ['error' => 'Слишком много попыток. Подождите пятнадцать минут.'], 429);
            return;
        }
        if (!$this->passwordOk($this->form('password', ''))) {
            $this->render('login.php', ['error' => 'Неверный пароль.'], 401);
            return;
        }
        session_regenerate_id(true);
        $_SESSION['admin'] = true;
        $this->redirect('/admin');
    }

    private function logout(): void
    {
        $this->checkCsrf();
        $_SESSION = [];
        session_regenerate_id(true);
        $this->redirect('/admin/login');
    }

    // ---------- модерация цитат ----------

    private function dashboard(): void
    {
        $this->requireAdmin();
        $status = (string)($_GET['status'] ?? 'pending');
        if (!in_array($status, ['pending', 'approved', 'rejected'], true)) {
            $status = 'pending';
        }
        $msg = (string)($_GET['msg'] ?? '');
        $db = $this->db();
        $this->render('dashboard.php', [
            'status' => $status,
            'rows' => $db->listQuotes($status),
            'totals' => $db->counts(),
            'notice' => MESSAGES[$msg] ?? '',
            'driver' => $db->driver,
        ]);
    }

    private function addQuote(): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        try {
            [$text, $author] = self::validateQuote($this->form('text'), $this->form('author', ''));
        } catch (HttpError) {
            $this->redirect('/admin?status=approved&msg=invalid');
            return;
        }
        $db = $this->db();
        if ($db->findDuplicate($text) !== null) {
            $this->redirect('/admin?status=approved&msg=duplicate');
            return;
        }
        $db->insertQuote($text, $author, 'approved', 'owner');
        $this->redirect('/admin?status=approved&msg=added');
    }

    private function editForm(int $id): void
    {
        $this->requireAdmin();
        $row = $this->db()->quoteRow($id);
        if ($row === null) {
            $this->redirect('/admin?msg=missing');
            return;
        }
        $this->render('edit.php', ['row' => $row]);
    }

    private function editQuote(int $id): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        try {
            [$text, $author] = self::validateQuote($this->form('text'), $this->form('author', ''));
        } catch (HttpError) {
            $this->redirect('/admin?msg=invalid');
            return;
        }
        $db = $this->db();
        $row = $db->quoteRow($id);
        if ($row === null) {
            $this->redirect('/admin?msg=missing');
            return;
        }
        $other = $db->findDuplicate($text);
        if ($other !== null && $other['id'] !== $id) {
            $this->redirect("/admin?status={$row['status']}&msg=duplicate");
            return;
        }
        $db->updateQuoteText($id, $text, $author);
        $this->redirect("/admin?status={$row['status']}&msg=saved");
    }

    private function approve(int $id): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $db = $this->db();
        if ($db->quoteRow($id) === null) {
            $this->redirect('/admin?msg=missing');
            return;
        }
        $db->setStatus($id, 'approved');
        $this->redirect('/admin?status=approved&msg=approved');
    }

    private function reject(int $id): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $db = $this->db();
        if ($db->quoteRow($id) === null) {
            $this->redirect('/admin?msg=missing');
            return;
        }
        $db->tx(function () use ($db, $id) {
            $db->setStatus($id, 'rejected');
            $db->dropRecentAssignments($id, today_utc());
        });
        $this->redirect('/admin?status=rejected&msg=rejected');
    }

    private function remove(int $id): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $db = $this->db();
        $row = $db->quoteRow($id);
        if ($row === null) {
            $this->redirect('/admin?msg=missing');
            return;
        }
        if ($db->assignmentCount($id) > 0) {
            $this->redirect("/admin?status={$row['status']}&msg=blocked");
            return;
        }
        $db->tx(fn () => $db->deleteQuote($id));
        $this->redirect('/admin?status=rejected&msg=deleted');
    }

    // ---------- поддержка проекта ----------

    private function supportAdmin(): void
    {
        $this->requireAdmin();
        $db = $this->db();
        $msg = (string)($_GET['msg'] ?? '');
        $this->render('support_admin.php', [
            'intro' => $db->supportIntro(),
            'methods' => $db->supportMethods(),
            'notice' => MESSAGES[$msg] ?? '',
        ]);
    }

    private function saveSupportIntro(): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $text = trim(str_replace("\r\n", "\n", $this->form('intro', '')));
        if (str_len($text) > 2000) {
            $this->redirect('/admin/support?msg=support-invalid');
            return;
        }
        $this->db()->setSupportIntro($text);
        $this->redirect('/admin/support?msg=support-saved');
    }

    private function supportFields(): ?array
    {
        return self::cleanSupportFields(
            $this->form('title'),
            $this->form('description', ''),
            $this->form('url', ''),
            $this->form('copy_value', '')
        );
    }

    private function addSupportMethod(): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $fields = $this->supportFields();
        if ($fields === null) {
            $this->redirect('/admin/support?msg=support-invalid');
            return;
        }
        $this->db()->insertSupportMethod($fields);
        $this->redirect('/admin/support?msg=support-added');
    }

    private function editSupportMethod(int $id): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $fields = $this->supportFields();
        if ($fields === null) {
            $this->redirect('/admin/support?msg=support-invalid');
            return;
        }
        if (!$this->db()->updateSupportMethod($id, $fields)) {
            $this->redirect('/admin/support?msg=missing');
            return;
        }
        $this->redirect('/admin/support?msg=support-updated');
    }

    private function toggleSupportMethod(int $id): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $this->db()->setSupportEnabled($id, $this->form('enabled') === '1');
        $this->redirect('/admin/support?msg=support-updated');
    }

    private function moveSupportMethod(int $id): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $db = $this->db();
        $step = $this->form('direction') === 'up' ? -1 : 1;
        $db->tx(fn () => $db->moveSupportMethod($id, $step));
        $this->redirect('/admin/support');
    }

    private function deleteSupportMethod(int $id): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $this->db()->deleteSupportMethod($id);
        $this->redirect('/admin/support?msg=support-deleted');
    }

    // ---------- резервная копия ----------

    private function exportJson(): void
    {
        $this->requireAdmin();
        $this->json($this->db()->exportPayload(), 200, ['Content-Disposition: attachment; filename=pinator-export.json']);
    }

    private function importJson(): void
    {
        $this->requireAdmin();
        $this->checkCsrf();
        $file = $_FILES['backup'] ?? null;
        if (!is_array($file) || ($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK || !is_uploaded_file((string)$file['tmp_name'])) {
            $this->redirect('/admin?msg=import-failed');
            return;
        }
        try {
            $data = json_decode((string)file_get_contents((string)$file['tmp_name']), true, 512, JSON_THROW_ON_ERROR);
            if (!is_array($data)) {
                throw new InvalidArgumentException('not an object');
            }
            $this->db()->importPayload($data);
        } catch (Throwable $e) {
            error_log('pinator import: ' . $e->getMessage());
            $this->redirect('/admin?msg=import-failed');
            return;
        }
        $this->redirect('/admin?status=approved&msg=imported');
    }
}

// ---------- шаблоны ----------

function e($value): string
{
    return htmlspecialchars((string)($value ?? ''), ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

function render_template(string $name, array $context): string
{
    $file = dirname(__DIR__) . '/templates/' . basename($name);
    $render = static function (string $__file, array $__ctx): string {
        extract($__ctx, EXTR_SKIP);
        ob_start();
        include $__file;
        return (string)ob_get_clean();
    };
    $body = $render($file, $context);
    $title = $context['__title'] ?? null;
    if (preg_match('/^<!--title:(.*?)-->\n?/u', $body, $m)) {
        $title = $m[1];
        $body = substr($body, strlen($m[0]));
    }
    return $render(dirname(__DIR__) . '/templates/layout.php', ['title' => $title ?? 'Пинатор', 'body' => $body]);
}
