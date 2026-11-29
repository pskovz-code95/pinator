<?php /** @var string $title */ /** @var string $body */ ?>
<!DOCTYPE html>
<html lang="ru">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title><?= e($title) ?></title>
  <style>
    :root {
      color-scheme: light;
      --bg: #f3f2ef;
      --paper: #fffcf8;
      --ink: #1a1a1a;
      --muted: #6d6a64;
      --line: #e4e0d8;
      --good: #1d6b3a;
      --bad: #8d2c2c;
      --warn: #8a5a12;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      background: var(--bg);
      color: var(--ink);
      font: 17px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    }
    a { color: inherit; }
    header.bar, footer.note {
      max-width: 820px;
      margin: 0 auto;
      padding: 20px 20px 0;
    }
    main {
      max-width: 820px;
      margin: 0 auto;
      padding: 20px 20px 64px;
    }
    h1 { font-size: 28px; letter-spacing: -0.03em; margin: 0; }
    h2 { font-size: 20px; margin: 0 0 8px; }
    .muted { color: var(--muted); }
    .card {
      background: var(--paper);
      border: 1px solid var(--line);
      border-radius: 16px;
      padding: 18px;
      margin: 12px 0;
    }
    button, .button {
      appearance: none;
      border: 0;
      border-radius: 999px;
      background: var(--ink);
      color: white;
      font: 600 15px/1 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      padding: 12px 16px;
      min-height: 44px;
      text-decoration: none;
      display: inline-flex;
      align-items: center;
      justify-content: center;
    }
    button.ghost, a.ghost {
      background: transparent;
      color: var(--ink);
      border: 1px solid var(--line);
    }
    button.good { background: var(--good); }
    button.bad { background: var(--bad); }
    button.small, a.small { min-height: 40px; padding: 8px 12px; font-size: 14px; }
    textarea, input[type="text"], input[type="password"], input[type="email"] {
      width: 100%;
      border: 1px solid var(--line);
      border-radius: 12px;
      padding: 12px 14px;
      font: inherit;
      background: white;
      color: var(--ink);
    }
    textarea { min-height: 140px; resize: vertical; }
    label { display: block; font-size: 14px; color: var(--muted); margin: 12px 0 6px; }
    .row { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
    .tabs { display: flex; gap: 8px; flex-wrap: wrap; margin: 16px 0; }
    .tabs a {
      text-decoration: none;
      border-radius: 999px;
      padding: 8px 12px;
      background: white;
      border: 1px solid var(--line);
    }
    .tabs a.on { background: var(--ink); color: white; border-color: var(--ink); }
    .quote {
      font-family: "Iowan Old Style", Palatino, Georgia, serif;
      font-size: 22px;
      line-height: 1.35;
      margin: 0;
    }
    .author { text-align: right; color: #9a958c; margin: 10px 0 0; }
    .badge {
      display: inline-block;
      font-size: 13px;
      color: var(--warn);
      background: #f8efe1;
      border-radius: 999px;
      padding: 4px 8px;
    }
    .notice {
      background: #eef6ef;
      border-radius: 12px;
      padding: 12px 14px;
    }
    .error {
      background: #fbeeee;
      color: var(--bad);
      border-radius: 12px;
      padding: 12px 14px;
    }
    .stats { display: flex; gap: 16px; flex-wrap: wrap; color: var(--muted); font-size: 15px; }
    form.inline { display: inline; }
  </style>
</head>
<body>
<?= $body ?>
</body>
</html>
