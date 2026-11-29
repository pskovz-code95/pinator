<!--title:Модерация — Пинатор-->
<?php $csrf = e($csrf_token); ?>
<main>
  <div class="row" style="justify-content: space-between;">
    <h1>Модерация</h1>
    <p class="row">
      <a class="button ghost" href="<?= e($app->url('/admin/support')) ?>">Поддержать проект</a>
    </p>
    <form method="post" action="<?= e($app->url('/admin/logout')) ?>" class="inline">
      <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
      <button class="ghost" type="submit">Выйти</button>
    </form>
  </div>
  <p class="stats">
    <span>ожидают <?= (int)$totals['pending'] ?></span>
    <span>в ротации <?= (int)$totals['approved'] ?></span>
    <span>отклонены <?= (int)$totals['rejected'] ?></span>
    <span>жалоб <?= (int)$totals['reports'] ?></span>
  </p>
  <?php if ($notice !== ''): ?><p class="notice"><?= e($notice) ?></p><?php endif; ?>
  <nav class="tabs">
    <a href="<?= e($app->url('/admin?status=pending')) ?>" class="<?= $status === 'pending' ? 'on' : '' ?>">Ожидают</a>
    <a href="<?= e($app->url('/admin?status=approved')) ?>" class="<?= $status === 'approved' ? 'on' : '' ?>">В ротации</a>
    <a href="<?= e($app->url('/admin?status=rejected')) ?>" class="<?= $status === 'rejected' ? 'on' : '' ?>">Отклонённые</a>
  </nav>

  <details class="card">
    <summary><strong>Добавить цитату сразу в ротацию</strong></summary>
    <form method="post" action="<?= e($app->url('/admin/quotes')) ?>">
      <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
      <label for="text">Текст</label>
      <textarea id="text" name="text" required maxlength="800" placeholder="Цитата или пословица"></textarea>
      <label for="author">Автор, если есть</label>
      <input id="author" name="author" type="text" maxlength="80" placeholder="Например, Тайская пословица">
      <p><button type="submit">Опубликовать</button></p>
    </form>
  </details>

  <?php if (!$rows): ?>
    <p class="muted">В этом разделе пусто.</p>
  <?php endif; ?>
  <?php foreach ($rows as $row): $id = (int)$row['id']; ?>
    <article class="card">
      <p class="quote"><?= nl2br(e($row['text']), false) ?></p>
      <?php if (!empty($row['author'])): ?><p class="author"><?= e($row['author']) ?></p><?php endif; ?>
      <p class="muted"><?= e(SOURCE_LABEL[$row['source']] ?? $row['source']) ?> · <?= e(substr((string)$row['created_at'], 0, 10)) ?></p>
      <?php if ((int)$row['report_count'] > 0): ?>
        <p><span class="badge">Жалобы: <?= (int)$row['report_count'] ?></span></p>
      <?php endif; ?>
      <div class="row">
        <?php if ($row['status'] !== 'approved'): ?>
          <form method="post" action="<?= e($app->url("/admin/quotes/$id/approve")) ?>" class="inline">
            <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
            <button class="good small" type="submit">Одобрить</button>
          </form>
        <?php endif; ?>
        <?php if ($row['status'] !== 'rejected'): ?>
          <form method="post" action="<?= e($app->url("/admin/quotes/$id/reject")) ?>" class="inline">
            <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
            <button class="bad small" type="submit">Отклонить</button>
          </form>
        <?php endif; ?>
        <a class="button ghost small" href="<?= e($app->url("/admin/quotes/$id")) ?>">Изменить</a>
        <form method="post" action="<?= e($app->url("/admin/quotes/$id/delete")) ?>" class="inline" onsubmit="return confirm('Удалить цитату безвозвратно?');">
          <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
          <button class="ghost small" type="submit">Удалить</button>
        </form>
      </div>
    </article>
  <?php endforeach; ?>

  <div class="card">
    <h2>Резервная копия</h2>
    <p class="row"><a class="button ghost" href="<?= e($app->url('/admin/export.json')) ?>">Скачать резервную копию JSON</a></p>
    <form method="post" action="<?= e($app->url('/admin/import')) ?>" enctype="multipart/form-data" onsubmit="return confirm('Все цитаты, дни и способы поддержки заменятся содержимым файла. Продолжить?');">
      <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
      <label for="backup">Восстановить из файла (заменит всё текущее)</label>
      <input id="backup" name="backup" type="file" accept=".json,application/json" required>
      <p><button class="ghost small" type="submit">Загрузить копию</button></p>
    </form>
    <p class="muted">База: <?= $driver === 'mysql' ? 'MySQL' : 'SQLite' ?>. Копия подходит и для переезда между ними.</p>
  </div>
</main>
