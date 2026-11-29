<!--title:Пинатор-->
<main>
  <h1>Пинатор</h1>
  <p class="muted">Сервер дневной цитаты. Само приложение живёт на iPhone. Здесь только то, что проходит к читателям после проверки.</p>
  <div class="card">
    <p class="quote">Одна мысль в день. Чужие тексты не публикуются сами.</p>
  </div>
  <p class="row">
    <a class="button" href="<?= e($app->url('/admin')) ?>">Модерация</a>
    <a class="button ghost" href="<?= e($app->url('/privacy')) ?>">Конфиденциальность</a>
    <a class="button ghost" href="<?= e($app->url('/support')) ?>">Поддержка</a>
  </p>
</main>
