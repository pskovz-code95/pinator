<?php
/*
 * «Пинатор» — сервер дневной цитаты для обычного PHP-хостинга (sweb.ru и подобные).
 * Все запросы приходят сюда через .htaccess. Настройки — в config.php.
 */

declare(strict_types=1);

if (PHP_VERSION_ID < 80100) {
    http_response_code(500);
    header('Content-Type: text/plain; charset=utf-8');
    echo "Пинатору нужен PHP 8.1 или новее. Сейчас: " . PHP_VERSION . ". Переключите версию PHP в панели хостинга.";
    exit;
}

// Проверка на своём компьютере: php -S 127.0.0.1:8080 index.php

// Для локальной проверки путь к настройкам можно подменить переменной окружения PINATOR_CONFIG.
$configFile = getenv('PINATOR_CONFIG') ?: __DIR__ . '/config.php';
$config = file_exists($configFile) ? require $configFile : require __DIR__ . '/config.example.php';
if (!is_array($config)) {
    $config = [];
}

if (strtolower((string)($config['DB_DRIVER'] ?? 'sqlite')) !== 'mysql' && !extension_loaded('pdo_sqlite')) {
    http_response_code(500);
    header('Content-Type: application/json');
    echo json_encode(['detail' => 'На хостинге не включено расширение PHP pdo_sqlite. Включите его в панели или переключите config.php на MySQL.'], JSON_UNESCAPED_UNICODE);
    exit;
}

require __DIR__ . '/src/app.php';

(new App($config))->handle();
