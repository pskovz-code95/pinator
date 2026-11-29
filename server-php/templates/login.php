<!--title:Вход — Пинатор-->
<main>
  <h1>Пинатор</h1>
  <p class="muted">Модерация. Сюда попадают тексты, которые ещё нельзя показывать.</p>
  <?php if (!empty($error)): ?><p class="error"><?= e($error) ?></p><?php endif; ?>
  <form method="post" action="<?= e($app->url('/admin/login')) ?>" class="card">
    <input type="hidden" name="csrf_token" value="<?= e($csrf_token) ?>">
    <label for="password">Пароль</label>
    <input id="password" name="password" type="password" autocomplete="current-password" required>
    <p><button type="submit">Войти</button></p>
  </form>
</main>
