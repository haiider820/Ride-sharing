<?php
/** Fare rules: edit the single pricing row. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once dirname(__DIR__) . '/api/lib/pricing.php';

$admin = require_admin_session();

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $rule = get_or_create_rule();
    $data = [];
    foreach (['base_fare', 'per_km', 'per_minute', 'minimum_fare',
                 'car_multiplier', 'bike_multiplier', 'van_multiplier',
                 'peak_multiplier', 'night_multiplier', 'commission_percent'] as $field) {
        $value = round((float) ($_POST[$field] ?? 0), 2);
        if ($value < 0) {
            $value = 0.0;
        }
        $data[$field] = $value;
    }
    foreach (['night_start_hour', 'night_end_hour'] as $field) {
        $data[$field] = min(23, max(0, (int) ($_POST[$field] ?? 0)));
    }
    if ($data['commission_percent'] > 100) {
        $data['commission_percent'] = 100.0;
    }
    update_row('fare_rules', (int) $rule['id'], $data);
    header('Location: fares.php?saved=1');
    exit;
}

$rule = get_or_create_rule();
$fields = [
    'base_fare' => 'Base fare',
    'per_km' => 'Per km',
    'per_minute' => 'Per minute',
    'minimum_fare' => 'Minimum fare',
    'car_multiplier' => 'Car multiplier',
    'bike_multiplier' => 'Bike multiplier',
    'van_multiplier' => 'Van multiplier',
    'peak_multiplier' => 'Peak multiplier',
    'night_multiplier' => 'Night multiplier',
    'commission_percent' => 'Commission %',
    'night_start_hour' => 'Night surge start (hour)',
    'night_end_hour' => 'Night surge end (hour)',
];

$page = 'fares';
$title = 'Fare rules';
require __DIR__ . '/includes/header.php';
?>
<?php if (($_GET['saved'] ?? '') === '1'): ?><div class="ok">Fare rules saved. They apply to the next estimate immediately.</div><?php endif; ?>
<div class="panel">
  <p class="muted" style="margin-top:0">
    One rule drives every fare estimate: base + per km + per minute, times the vehicle
    multiplier and any surge, floored at the minimum. Commission is the platform's cut.
  </p>
  <form method="post" action="fares.php">
    <?= csrf_field() ?>
    <div class="grid2">
      <?php foreach ($fields as $field => $label): ?>
        <div>
          <label for="<?= e($field) ?>"><?= e($label) ?></label>
          <input id="<?= e($field) ?>" type="number" step="0.01" name="<?= e($field) ?>"
                 value="<?= e($rule[$field]) ?>">
        </div>
      <?php endforeach; ?>
    </div>
    <button class="primary" type="submit" style="margin-top:18px">Save fare rules</button>
  </form>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
