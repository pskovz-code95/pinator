<?php
/*
 * Хранилище: цитаты, очередь модерации, назначение цитаты на день, поддержка.
 * Логика повторяет backend/app/db.py. День — строка YYYY-MM-DD от телефона.
 * Новый день получает цитату по формуле (дата − 2020-01-01).days % число_одобренных,
 * индекс по id одобренных цитат по возрастанию — как в приложении без сети.
 */

declare(strict_types=1);

const PINATOR_ANCHOR = '2020-01-01';
const MAX_BACKFILL_DAYS = 120;
const SUPPORT_INTRO = 'Пинатор без рекламы и платной подписки. Сервер с цитатами и время на проверку '
    . 'чужих текстов держатся на поддержке читателей. Если дневная мысль была кстати, '
    . 'её можно отблагодарить удобным способом.';
const SUPPORT_EXAMPLE_TITLE = 'Пример: номер карты (замените в админке)';
const SUPPORT_EXAMPLE_DESCRIPTION = 'Образец. Удалите эту карточку и добавьте свой способ: карту, кошелёк или телефон.';
const SUPPORT_EXAMPLE_VALUE = '0000 0000 0000 0000';

final class LookupFailure extends RuntimeException {}
final class BadDay extends RuntimeException {}

function utcnow(): string
{
    return gmdate('Y-m-d\TH:i:s\Z');
}

function today_utc(): string
{
    return gmdate('Y-m-d');
}

/** Номер дня от 1970-01-01 для строки YYYY-MM-DD. */
function day_number(string $day): int
{
    [$y, $m, $d] = array_map('intval', explode('-', $day));
    // Алгоритм days_from_civil (Howard Hinnant), не зависит от часового пояса.
    $y -= $m <= 2 ? 1 : 0;
    $era = intdiv($y >= 0 ? $y : $y - 399, 400);
    $yoe = $y - $era * 400;
    $doy = intdiv(153 * ($m + ($m > 2 ? -3 : 9)) + 2, 5) + $d - 1;
    $doe = $yoe * 365 + intdiv($yoe, 4) - intdiv($yoe, 100) + $doy;
    return $era * 146097 + $doe - 719468;
}

function day_from_number(int $z): string
{
    $z += 719468;
    $era = intdiv($z >= 0 ? $z : $z - 146096, 146097);
    $doe = $z - $era * 146097;
    $yoe = intdiv($doe - intdiv($doe, 1460) + intdiv($doe, 36524) - intdiv($doe, 146096), 365);
    $y = $yoe + $era * 400;
    $doy = $doe - (365 * $yoe + intdiv($yoe, 4) - intdiv($yoe, 100));
    $mp = intdiv(5 * $doy + 2, 153);
    $d = $doy - intdiv(153 * $mp + 2, 5) + 1;
    $m = $mp + ($mp < 10 ? 3 : -9);
    if ($m <= 2) {
        $y++;
    }
    return sprintf('%04d-%02d-%02d', $y, $m, $d);
}

function add_days(string $day, int $delta): string
{
    return day_from_number(day_number($day) + $delta);
}

function rotation_index(string $day, int $count): int
{
    if ($count <= 0) {
        return 0;
    }
    $diff = day_number($day) - day_number(PINATOR_ANCHOR);
    $r = $diff % $count;
    return $r < 0 ? $r + $count : $r; // как % в Python
}

/** Строгая проверка даты: только YYYY-MM-DD и существующий день. */
function parse_day(string $value): string
{
    if (!preg_match('/^(\d{4})-(\d{2})-(\d{2})$/D', $value, $m)
        || (int)$m[1] < 1
        || !checkdate((int)$m[2], (int)$m[3], (int)$m[1])) {
        throw new BadDay('Некорректная дата.');
    }
    return $value;
}

function str_len(string $s): int
{
    return function_exists('mb_strlen') ? mb_strlen($s, 'UTF-8') : (int)preg_match_all('/./us', $s);
}

function str_lower(string $s): string
{
    return function_exists('mb_strtolower') ? mb_strtolower($s, 'UTF-8') : strtolower($s);
}

/** " ".join(text.split()) из Python. */
function squash_spaces(string $s): string
{
    $parts = preg_split('/[\s\x{00A0}\x{1680}\x{2000}-\x{200A}\x{2028}\x{2029}\x{202F}\x{205F}\x{3000}\x{1C}-\x{1F}\x{85}]+/u', $s, -1, PREG_SPLIT_NO_EMPTY);
    return implode(' ', $parts ?: []);
}

function normalize_text(string $text): string
{
    return str_lower(squash_spaces($text));
}

function blank_to_none(?string $value): ?string
{
    if ($value === null) {
        return null;
    }
    $clean = trim($value);
    return $clean === '' ? null : $clean;
}

final class Store
{
    public PDO $pdo;
    public string $driver;

    public function __construct(array $config)
    {
        $this->driver = strtolower((string)($config['DB_DRIVER'] ?? 'sqlite')) === 'mysql' ? 'mysql' : 'sqlite';
        $options = [
            PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        ];
        if ($this->driver === 'mysql') {
            $dsn = sprintf(
                'mysql:host=%s;port=%d;dbname=%s;charset=utf8mb4',
                $config['DB_HOST'] ?? 'localhost',
                (int)($config['DB_PORT'] ?? 3306),
                $config['DB_NAME'] ?? ''
            );
            $this->pdo = new PDO($dsn, (string)($config['DB_USER'] ?? ''), (string)($config['DB_PASSWORD'] ?? ''), $options);
            $this->pdo->exec("SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci");
        } else {
            $path = (string)($config['DB_PATH'] ?? (dirname(__DIR__) . '/data/pinator.sqlite'));
            $dir = dirname($path);
            if (!is_dir($dir)) {
                @mkdir($dir, 0700, true);
            }
            $this->pdo = new PDO('sqlite:' . $path, null, null, $options);
            $this->pdo->exec('PRAGMA foreign_keys = ON');
            $this->pdo->exec('PRAGMA busy_timeout = 5000');
        }
        $this->init();
    }

    private function schema(): array
    {
        if ($this->driver === 'mysql') {
            $t = 'ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci';
            return [
                "CREATE TABLE IF NOT EXISTS quotes (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    text TEXT NOT NULL,
                    author VARCHAR(255) NULL,
                    status VARCHAR(16) NOT NULL,
                    source VARCHAR(16) NOT NULL,
                    created_at VARCHAR(32) NOT NULL,
                    updated_at VARCHAR(32) NOT NULL,
                    reviewed_at VARCHAR(32) NULL,
                    INDEX idx_quotes_status (status)
                ) $t",
                "CREATE TABLE IF NOT EXISTS daily_assignments (
                    day VARCHAR(10) PRIMARY KEY,
                    quote_id INT NOT NULL,
                    created_at VARCHAR(32) NOT NULL,
                    INDEX idx_assign_quote (quote_id)
                ) $t",
                "CREATE TABLE IF NOT EXISTS reports (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    quote_id INT NOT NULL,
                    reason VARCHAR(40) NOT NULL,
                    created_at VARCHAR(32) NOT NULL,
                    INDEX idx_reports_quote (quote_id)
                ) $t",
                "CREATE TABLE IF NOT EXISTS support_settings (
                    id INT PRIMARY KEY,
                    intro TEXT NOT NULL,
                    updated_at VARCHAR(32) NOT NULL
                ) $t",
                "CREATE TABLE IF NOT EXISTS support_methods (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    title VARCHAR(255) NOT NULL,
                    description TEXT NULL,
                    url TEXT NULL,
                    copy_value VARCHAR(255) NULL,
                    enabled TINYINT NOT NULL DEFAULT 1,
                    sort_order INT NOT NULL,
                    created_at VARCHAR(32) NOT NULL,
                    updated_at VARCHAR(32) NOT NULL
                ) $t",
                "CREATE TABLE IF NOT EXISTS rate_hits (
                    id INT AUTO_INCREMENT PRIMARY KEY,
                    bucket VARCHAR(80) NOT NULL,
                    hit_at INT NOT NULL,
                    INDEX idx_rate_bucket (bucket, hit_at)
                ) $t",
            ];
        }
        return [
            "CREATE TABLE IF NOT EXISTS quotes (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                text TEXT NOT NULL,
                author TEXT,
                status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
                source TEXT NOT NULL CHECK (source IN ('seed', 'owner', 'user')),
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                reviewed_at TEXT
            )",
            "CREATE TABLE IF NOT EXISTS daily_assignments (
                day TEXT PRIMARY KEY,
                quote_id INTEGER NOT NULL REFERENCES quotes(id),
                created_at TEXT NOT NULL
            )",
            "CREATE TABLE IF NOT EXISTS reports (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                quote_id INTEGER NOT NULL REFERENCES quotes(id),
                reason TEXT NOT NULL,
                created_at TEXT NOT NULL
            )",
            "CREATE INDEX IF NOT EXISTS idx_quotes_status ON quotes(status)",
            "CREATE INDEX IF NOT EXISTS idx_reports_quote ON reports(quote_id)",
            "CREATE TABLE IF NOT EXISTS support_settings (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                intro TEXT NOT NULL,
                updated_at TEXT NOT NULL
            )",
            "CREATE TABLE IF NOT EXISTS support_methods (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                description TEXT,
                url TEXT,
                copy_value TEXT,
                enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
                sort_order INTEGER NOT NULL,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            )",
            "CREATE TABLE IF NOT EXISTS rate_hits (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                bucket TEXT NOT NULL,
                hit_at INTEGER NOT NULL
            )",
            "CREATE INDEX IF NOT EXISTS idx_rate_bucket ON rate_hits(bucket, hit_at)",
        ];
    }

    private function init(): void
    {
        foreach ($this->schema() as $sql) {
            $this->pdo->exec($sql);
        }
        $this->tx(function () {
            $count = (int)$this->value('SELECT COUNT(*) FROM quotes');
            if ($count === 0) {
                $now = utcnow();
                $stmt = $this->pdo->prepare(
                    "INSERT INTO quotes (text, author, status, source, created_at, updated_at, reviewed_at)
                     VALUES (?, ?, 'approved', 'seed', ?, ?, ?)"
                );
                foreach (require __DIR__ . '/seed_quotes.php' as [$text, $author]) {
                    $stmt->execute([$text, $author, $now, $now, $now]);
                }
            }
            $this->ensureSupport();
        });
    }

    public function tx(callable $fn)
    {
        if ($this->pdo->inTransaction()) {
            return $fn();
        }
        $this->pdo->beginTransaction();
        try {
            $result = $fn();
            $this->pdo->commit();
            return $result;
        } catch (Throwable $e) {
            $this->pdo->rollBack();
            throw $e;
        }
    }

    public function run(string $sql, array $params = []): PDOStatement
    {
        $stmt = $this->pdo->prepare($sql);
        $stmt->execute($params);
        return $stmt;
    }

    public function all(string $sql, array $params = []): array
    {
        return $this->run($sql, $params)->fetchAll();
    }

    public function one(string $sql, array $params = []): ?array
    {
        $row = $this->run($sql, $params)->fetch();
        return $row === false ? null : $row;
    }

    public function value(string $sql, array $params = [])
    {
        return $this->run($sql, $params)->fetchColumn();
    }

    // ---------- цитаты и дни ----------

    public static function quoteDict(array $row): array
    {
        return ['id' => (int)$row['id'], 'text' => (string)$row['text'], 'author' => $row['author'] === null ? null : (string)$row['author']];
    }

    public function approvedIds(): array
    {
        return array_map('intval', array_column($this->all("SELECT id FROM quotes WHERE status = 'approved' ORDER BY id ASC"), 'id'));
    }

    private function insertAssignment(string $day): void
    {
        $ids = $this->approvedIds();
        if (!$ids) {
            throw new LookupFailure('Пока нет одобренных цитат.');
        }
        $quoteId = $ids[rotation_index($day, count($ids))];
        $ignore = $this->driver === 'mysql' ? 'INSERT IGNORE' : 'INSERT OR IGNORE';
        $this->run("$ignore INTO daily_assignments (day, quote_id, created_at) VALUES (?, ?, ?)", [$day, $quoteId, utcnow()]);
    }

    /** Заполняет пропуски от первого известного дня до target, не глубже 120 дней. */
    public function ensureAssignments(string $target, string $today): void
    {
        $earliest = add_days($today, -1);
        $latest = add_days($today, 2);
        $existing = array_map('strval', array_column($this->all('SELECT day FROM daily_assignments'), 'day'));
        if ($target < $earliest || $target > $latest) {
            if (!in_array($target, $existing, true)) {
                throw new BadDay('Эту дату ещё нельзя открыть.');
            }
            return;
        }
        if (!$existing) {
            $this->insertAssignment($target);
            return;
        }
        $start = min($existing);
        if ($target < $start) {
            $this->insertAssignment($target);
            $start = $target;
        }
        $end = max($target, max($existing));
        if (day_number($end) - day_number($start) > MAX_BACKFILL_DAYS) {
            $start = add_days($end, -MAX_BACKFILL_DAYS);
        }
        $known = array_flip($existing);
        for ($n = day_number($start), $last = day_number($end); $n <= $last; $n++) {
            $day = day_from_number($n);
            if (!isset($known[$day])) {
                $this->insertAssignment($day);
            }
        }
    }

    public function fetchSync(string $target): array
    {
        $quotes = array_map(
            [self::class, 'quoteDict'],
            $this->all("SELECT id, text, author FROM quotes WHERE status = 'approved' ORDER BY id ASC LIMIT 5000")
        );
        $since = add_days($target, -MAX_BACKFILL_DAYS);
        $assignments = [];
        foreach ($this->all(
            'SELECT a.day, q.id, q.text, q.author
             FROM daily_assignments a JOIN quotes q ON q.id = a.quote_id
             WHERE a.day <= ? AND a.day >= ? ORDER BY a.day ASC',
            [$target, $since]
        ) as $row) {
            $assignments[] = ['date' => (string)$row['day'], 'quote' => self::quoteDict($row)];
        }
        return ['date' => $target, 'quotes' => $quotes, 'assignments' => $assignments];
    }

    public function findDuplicate(string $text): ?array
    {
        $wanted = normalize_text($text);
        foreach ($this->all("SELECT id, text, status FROM quotes WHERE status != 'rejected'") as $row) {
            if (normalize_text((string)$row['text']) === $wanted) {
                $row['id'] = (int)$row['id'];
                return $row;
            }
        }
        return null;
    }

    public function insertQuote(string $text, ?string $author, string $status, string $source): int
    {
        $now = utcnow();
        $this->run(
            'INSERT INTO quotes (text, author, status, source, created_at, updated_at, reviewed_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [$text, $author, $status, $source, $now, $now, $status === 'approved' ? $now : null]
        );
        return (int)$this->pdo->lastInsertId();
    }

    public function setStatus(int $id, string $status): void
    {
        $now = utcnow();
        $this->run('UPDATE quotes SET status = ?, updated_at = ?, reviewed_at = ? WHERE id = ?', [$status, $now, $now, $id]);
    }

    public function dropRecentAssignments(int $quoteId, string $today): void
    {
        $this->run('DELETE FROM daily_assignments WHERE quote_id = ? AND day >= ?', [$quoteId, add_days($today, -1)]);
    }

    public function updateQuoteText(int $id, string $text, ?string $author): void
    {
        $this->run('UPDATE quotes SET text = ?, author = ?, updated_at = ? WHERE id = ?', [$text, $author, utcnow(), $id]);
    }

    public function quoteRow(int $id): ?array
    {
        return $this->one('SELECT * FROM quotes WHERE id = ?', [$id]);
    }

    public function assignmentCount(int $quoteId): int
    {
        return (int)$this->value('SELECT COUNT(*) FROM daily_assignments WHERE quote_id = ?', [$quoteId]);
    }

    public function deleteQuote(int $id): void
    {
        $this->run('DELETE FROM reports WHERE quote_id = ?', [$id]);
        $this->run('DELETE FROM quotes WHERE id = ?', [$id]);
    }

    public function addReport(int $quoteId, string $reason): void
    {
        $this->run('INSERT INTO reports (quote_id, reason, created_at) VALUES (?, ?, ?)', [$quoteId, $reason, utcnow()]);
    }

    public function listQuotes(string $status): array
    {
        return $this->all(
            'SELECT q.*, (SELECT COUNT(*) FROM reports r WHERE r.quote_id = q.id) AS report_count
             FROM quotes q WHERE q.status = ? ORDER BY q.created_at DESC, q.id DESC LIMIT 200',
            [$status]
        );
    }

    public function counts(): array
    {
        $result = ['pending' => 0, 'approved' => 0, 'rejected' => 0, 'reports' => 0];
        foreach ($this->all('SELECT status, COUNT(*) AS n FROM quotes GROUP BY status') as $row) {
            $result[$row['status']] = (int)$row['n'];
        }
        $result['reports'] = (int)$this->value('SELECT COUNT(*) FROM reports');
        return $result;
    }

    // ---------- резервная копия ----------

    private static function ints(array $rows, array $cols): array
    {
        foreach ($rows as &$row) {
            foreach ($cols as $col) {
                if (array_key_exists($col, $row) && $row[$col] !== null) {
                    $row[$col] = (int)$row[$col];
                }
            }
        }
        return $rows;
    }

    public function exportPayload(): array
    {
        $settings = $this->one('SELECT intro, updated_at FROM support_settings WHERE id = 1');
        return [
            'quotes' => self::ints($this->all('SELECT * FROM quotes ORDER BY id'), ['id']),
            'assignments' => self::ints($this->all('SELECT * FROM daily_assignments ORDER BY day'), ['quote_id']),
            'reports' => self::ints($this->all('SELECT * FROM reports ORDER BY id'), ['id', 'quote_id']),
            'support' => [
                'intro' => $settings ? (string)$settings['intro'] : '',
                'updated_at' => $settings['updated_at'] ?? null,
                'methods' => self::ints(
                    $this->all('SELECT * FROM support_methods ORDER BY sort_order ASC, id ASC'),
                    ['id', 'enabled', 'sort_order']
                ),
            ],
        ];
    }

    /** Полностью заменяет данные содержимым резервной копии (формат exportPayload / Python-версии). */
    public function importPayload(array $data): array
    {
        foreach (['quotes', 'assignments', 'reports'] as $key) {
            if (!isset($data[$key]) || !is_array($data[$key])) {
                throw new InvalidArgumentException("В файле нет раздела «{$key}».");
            }
        }
        $now = utcnow();
        return $this->tx(function () use ($data, $now) {
            foreach (['reports', 'daily_assignments', 'quotes', 'support_methods', 'support_settings'] as $table) {
                $this->run("DELETE FROM $table");
            }
            if ($this->driver === 'sqlite') {
                $this->run("DELETE FROM sqlite_sequence WHERE name IN ('quotes', 'reports', 'support_methods')");
            }
            $ids = [];
            foreach ($data['quotes'] as $q) {
                $status = in_array($q['status'] ?? '', ['pending', 'approved', 'rejected'], true) ? $q['status'] : 'pending';
                $source = in_array($q['source'] ?? '', ['seed', 'owner', 'user'], true) ? $q['source'] : 'owner';
                $text = (string)($q['text'] ?? '');
                if ($text === '' || !isset($q['id'])) {
                    continue;
                }
                $this->run(
                    'INSERT INTO quotes (id, text, author, status, source, created_at, updated_at, reviewed_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
                    [(int)$q['id'], $text, blank_to_none($q['author'] ?? null), $status, $source,
                     (string)($q['created_at'] ?? $now), (string)($q['updated_at'] ?? $now), $q['reviewed_at'] ?? null]
                );
                $ids[(int)$q['id']] = true;
            }
            $days = 0;
            foreach ($data['assignments'] as $a) {
                $qid = (int)($a['quote_id'] ?? 0);
                $day = (string)($a['day'] ?? '');
                if (!isset($ids[$qid]) || !preg_match('/^\d{4}-\d{2}-\d{2}$/D', $day)) {
                    continue;
                }
                $this->run('INSERT INTO daily_assignments (day, quote_id, created_at) VALUES (?, ?, ?)', [$day, $qid, (string)($a['created_at'] ?? $now)]);
                $days++;
            }
            foreach ($data['reports'] as $r) {
                $qid = (int)($r['quote_id'] ?? 0);
                if (!isset($ids[$qid])) {
                    continue;
                }
                $this->run('INSERT INTO reports (id, quote_id, reason, created_at) VALUES (?, ?, ?, ?)', [isset($r['id']) ? (int)$r['id'] : null, $qid, (string)($r['reason'] ?? 'other'), (string)($r['created_at'] ?? $now)]);
            }
            $support = is_array($data['support'] ?? null) ? $data['support'] : null;
            if ($support !== null) {
                $this->run('INSERT INTO support_settings (id, intro, updated_at) VALUES (1, ?, ?)', [(string)($support['intro'] ?? ''), (string)($support['updated_at'] ?? $now)]);
                foreach (($support['methods'] ?? []) as $i => $m) {
                    if (!is_array($m) || trim((string)($m['title'] ?? '')) === '') {
                        continue;
                    }
                    $this->run(
                        'INSERT INTO support_methods (id, title, description, url, copy_value, enabled, sort_order, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
                        [isset($m['id']) ? (int)$m['id'] : null, (string)$m['title'], blank_to_none($m['description'] ?? null), blank_to_none($m['url'] ?? null), blank_to_none($m['copy_value'] ?? null),
                         empty($m['enabled']) ? 0 : 1, (int)($m['sort_order'] ?? (($i + 1) * 10)), (string)($m['created_at'] ?? $now), (string)($m['updated_at'] ?? $now)]
                    );
                }
            } else {
                $this->ensureSupport();
            }
            return ['quotes' => count($ids), 'days' => $days];
        });
    }

    // ---------- поддержка проекта ----------

    public function ensureSupport(): void
    {
        if ($this->one('SELECT id FROM support_settings WHERE id = 1') !== null) {
            return;
        }
        $now = utcnow();
        $this->run('INSERT INTO support_settings (id, intro, updated_at) VALUES (1, ?, ?)', [SUPPORT_INTRO, $now]);
        $this->run(
            'INSERT INTO support_methods (title, description, url, copy_value, enabled, sort_order, created_at, updated_at)
             VALUES (?, ?, NULL, ?, 1, 10, ?, ?)',
            [SUPPORT_EXAMPLE_TITLE, SUPPORT_EXAMPLE_DESCRIPTION, SUPPORT_EXAMPLE_VALUE, $now, $now]
        );
    }

    public function supportPublic(): array
    {
        $intro = $this->value('SELECT intro FROM support_settings WHERE id = 1');
        $methods = [];
        foreach ($this->all(
            'SELECT id, title, description, url, copy_value FROM support_methods WHERE enabled = 1 ORDER BY sort_order ASC, id ASC'
        ) as $row) {
            $methods[] = [
                'id' => (int)$row['id'],
                'title' => (string)$row['title'],
                'description' => $row['description'],
                'url' => $row['url'],
                'copy_value' => $row['copy_value'],
            ];
        }
        return ['intro' => $intro === false ? '' : (string)$intro, 'methods' => $methods];
    }

    public function supportMethods(): array
    {
        return $this->all('SELECT * FROM support_methods ORDER BY sort_order ASC, id ASC');
    }

    public function supportIntro(): string
    {
        $intro = $this->value('SELECT intro FROM support_settings WHERE id = 1');
        return $intro === false ? '' : (string)$intro;
    }

    public function setSupportIntro(string $intro): void
    {
        $this->run('UPDATE support_settings SET intro = ?, updated_at = ? WHERE id = 1', [$intro, utcnow()]);
    }

    public function insertSupportMethod(array $f): int
    {
        $now = utcnow();
        $order = (int)$this->value('SELECT COALESCE(MAX(sort_order), 0) FROM support_methods') + 10;
        $this->run(
            'INSERT INTO support_methods (title, description, url, copy_value, enabled, sort_order, created_at, updated_at)
             VALUES (?, ?, ?, ?, 1, ?, ?, ?)',
            [$f['title'], $f['description'], $f['url'], $f['copy_value'], $order, $now, $now]
        );
        return (int)$this->pdo->lastInsertId();
    }

    public function updateSupportMethod(int $id, array $f): bool
    {
        if ($this->one('SELECT id FROM support_methods WHERE id = ?', [$id]) === null) {
            return false;
        }
        $this->run(
            'UPDATE support_methods SET title = ?, description = ?, url = ?, copy_value = ?, updated_at = ? WHERE id = ?',
            [$f['title'], $f['description'], $f['url'], $f['copy_value'], utcnow(), $id]
        );
        return true;
    }

    public function setSupportEnabled(int $id, bool $enabled): void
    {
        $this->run('UPDATE support_methods SET enabled = ?, updated_at = ? WHERE id = ?', [$enabled ? 1 : 0, utcnow(), $id]);
    }

    public function deleteSupportMethod(int $id): void
    {
        $this->run('DELETE FROM support_methods WHERE id = ?', [$id]);
    }

    public function moveSupportMethod(int $id, int $direction): void
    {
        $ids = array_map('intval', array_column($this->all('SELECT id FROM support_methods ORDER BY sort_order ASC, id ASC'), 'id'));
        $index = array_search($id, $ids, true);
        if ($index === false) {
            return;
        }
        $target = $index + $direction;
        if ($target < 0 || $target >= count($ids)) {
            return;
        }
        [$ids[$index], $ids[$target]] = [$ids[$target], $ids[$index]];
        $now = utcnow();
        foreach ($ids as $pos => $itemId) {
            $this->run('UPDATE support_methods SET sort_order = ?, updated_at = ? WHERE id = ?', [($pos + 1) * 10, $now, $itemId]);
        }
    }

    // ---------- ограничитель отправок ----------

    /** Скользящее окно. Ключ — хэш IP с секретом, записи старше окна стираются. */
    public function allow(string $bucket, int $limit, int $windowSeconds): bool
    {
        $now = time();
        return (bool)$this->tx(function () use ($bucket, $limit, $windowSeconds, $now) {
            $this->run('DELETE FROM rate_hits WHERE hit_at < ?', [$now - 3600 * 2]);
            $n = (int)$this->value('SELECT COUNT(*) FROM rate_hits WHERE bucket = ? AND hit_at > ?', [$bucket, $now - $windowSeconds]);
            if ($n >= $limit) {
                return false;
            }
            $this->run('INSERT INTO rate_hits (bucket, hit_at) VALUES (?, ?)', [$bucket, $now]);
            return true;
        });
    }
}
