<!--title:Поддержка проекта — Пинатор-->
<?php $csrf = e($csrf_token); ?>
<main>
  <p><a href="<?= e($app->url('/admin')) ?>">← К цитатам</a></p>
  <h1>Поддержать проект</h1>
  <p class="muted">Этот текст и способы видят читатели в приложении. В сборке для App Store ссылки и реквизиты скрыты, остаётся только вступление. Номера карт в само вступление не пишите.</p>
  <?php if ($notice !== ''): ?><p class="notice"><?= e($notice) ?></p><?php endif; ?>

  <form method="post" action="<?= e($app->url('/admin/support/intro')) ?>" class="card">
    <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
    <label for="intro">Почему стоит поддержать</label>
    <textarea id="intro" name="intro" maxlength="2000"><?= e($intro) ?></textarea>
    <p><button type="submit">Сохранить текст</button></p>
  </form>

  <h2>Способы</h2>
  <?php if (!$methods): ?>
    <p class="muted">Пока ни одного. Добавьте карту, кошелёк или телефон ниже.</p>
  <?php endif; ?>
  <?php foreach ($methods as $method): $id = (int)$method['id']; $on = (int)$method['enabled'] === 1; ?>
    <form method="post" action="<?= e($app->url("/admin/support/methods/$id")) ?>" class="card">
      <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
      <p class="muted"><?= $on ? 'показан' : 'скрыт' ?></p>
      <label for="title-<?= $id ?>">Название</label>
      <input id="title-<?= $id ?>" name="title" type="text" maxlength="80" required value="<?= e($method['title']) ?>">
      <label for="description-<?= $id ?>">Пояснение</label>
      <textarea id="description-<?= $id ?>" name="description" maxlength="500"><?= e($method['description'] ?? '') ?></textarea>
      <label for="url-<?= $id ?>">Ссылка</label>
      <input id="url-<?= $id ?>" name="url" type="text" maxlength="300" value="<?= e($method['url'] ?? '') ?>" placeholder="https://">
      <label for="copy-<?= $id ?>">Что скопировать</label>
      <input id="copy-<?= $id ?>" name="copy_value" type="text" maxlength="160" value="<?= e($method['copy_value'] ?? '') ?>" placeholder="Карта, кошелёк или телефон">
      <p class="row">
        <button type="submit">Сохранить</button>
      </p>
    </form>
    <div class="row" style="margin-top: -4px; margin-bottom: 16px;">
      <form method="post" action="<?= e($app->url("/admin/support/methods/$id/move")) ?>" class="inline">
        <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
        <input type="hidden" name="direction" value="up">
        <button class="ghost small" type="submit">Выше</button>
      </form>
      <form method="post" action="<?= e($app->url("/admin/support/methods/$id/move")) ?>" class="inline">
        <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
        <input type="hidden" name="direction" value="down">
        <button class="ghost small" type="submit">Ниже</button>
      </form>
      <form method="post" action="<?= e($app->url("/admin/support/methods/$id/toggle")) ?>" class="inline">
        <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
        <input type="hidden" name="enabled" value="<?= $on ? 0 : 1 ?>">
        <button class="ghost small" type="submit"><?= $on ? 'Скрыть' : 'Показать' ?></button>
      </form>
      <form method="post" action="<?= e($app->url("/admin/support/methods/$id/delete")) ?>" class="inline" onsubmit="return confirm('Удалить этот способ?');">
        <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
        <button class="bad small" type="submit">Удалить</button>
      </form>
    </div>
  <?php endforeach; ?>

  <form method="post" action="<?= e($app->url('/admin/support/methods')) ?>" class="card">
    <h2>Новый способ</h2>
    <input type="hidden" name="csrf_token" value="<?= $csrf ?>">
    <label for="new-title">Название</label>
    <input id="new-title" name="title" type="text" maxlength="80" required placeholder="Например, карта">
    <label for="new-description">Пояснение</label>
    <textarea id="new-description" name="description" maxlength="500"></textarea>
    <label for="new-url">Ссылка</label>
    <input id="new-url" name="url" type="text" maxlength="300" placeholder="https://">
    <label for="new-copy">Что скопировать</label>
    <input id="new-copy" name="copy_value" type="text" maxlength="160">
    <p><button type="submit">Добавить</button></p>
  </form>
</main>
