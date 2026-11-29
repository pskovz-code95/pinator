<!--title:Правка — Пинатор-->
<main>
  <p><a href="<?= e($app->url('/admin?status=' . $row['status'])) ?>">← К списку</a></p>
  <h1>Правка</h1>
  <p class="muted">Правка меняет текст и в уже прошедших днях: архив читает ту же запись.</p>
  <form method="post" action="<?= e($app->url('/admin/quotes/' . (int)$row['id'])) ?>" class="card">
    <input type="hidden" name="csrf_token" value="<?= e($csrf_token) ?>">
    <label for="text">Текст</label>
    <textarea id="text" name="text" required maxlength="800"><?= e($row['text']) ?></textarea>
    <label for="author">Автор</label>
    <input id="author" name="author" type="text" maxlength="80" value="<?= e($row['author'] ?? '') ?>">
    <p><button type="submit">Сохранить</button></p>
  </form>
</main>
