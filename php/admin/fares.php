<?php
/** Fare rules: edit the single pricing row. */
declare(strict_types=1);

require_once __DIR__ . '/includes/auth.php';
require_once __DIR__ . '/includes/csrf.php';
require_once __DIR__ . '/includes/audit.php';
require_once dirname(__DIR__) . '/api/lib/pricing.php';

$admin = require_admin_session();

$numericFields = [
    'base_fare', 'per_km', 'per_minute', 'minimum_fare',
    'car_multiplier', 'bike_multiplier', 'van_multiplier',
    'peak_multiplier', 'night_multiplier', 'commission_percent',
];

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $rule = get_or_create_rule();
    $data = [];
    foreach ($numericFields as $field) {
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
    fare_rule_cache_clear();
    admin_audit('fares.update', 'fare_rule', $rule['id'], json_encode($data));
    header('Location: fares.php?saved=1');
    exit;
}

$rule = get_or_create_rule();

// Grouped for the form; each entry is [label, step, min, max, hint, unit].
$groups = [
    'Base pricing' => [
        'base_fare' => ['Base fare', '0.01', 0, null, 'Charged once per trip.', 'Rs'],
        'per_km' => ['Per km', '0.01', 0, null, 'Distance part of the estimate.', 'Rs'],
        'per_minute' => ['Per minute', '0.01', 0, null, 'Time part of the estimate.', 'Rs'],
        'minimum_fare' => ['Minimum fare', '0.01', 0, null, 'The estimate never goes below this.', 'Rs'],
    ],
    'Vehicle multipliers' => [
        'car_multiplier' => ['Car', '0.01', 0, null, '', '×'],
        'bike_multiplier' => ['Bike', '0.01', 0, null, '', '×'],
        'van_multiplier' => ['Van', '0.01', 0, null, '', '×'],
    ],
    'Surge' => [
        'peak_multiplier' => ['Peak hours', '0.01', 0, null, 'Applied during busy hours.', '×'],
        'night_multiplier' => ['Night', '0.01', 0, null, 'Applied during the night window.', '×'],
        'night_start_hour' => ['Night starts', '1', 0, 23, 'Hour of day, PKT.', 'h'],
        'night_end_hour' => ['Night ends', '1', 0, 23, 'Hour of day, PKT.', 'h'],
    ],
    'Platform' => [
        'commission_percent' => ['Commission', '0.1', 0, 100, 'The platform cut, shown to drivers - never silently deducted.', '%'],
    ],
];

$page = 'fares';
$title = 'Fare rules';
require __DIR__ . '/includes/header.php';
?>
<?php if (($_GET['saved'] ?? '') === '1'): ?><div class="ok">Fare rules saved. They apply to the next estimate immediately.</div><?php endif; ?>
<div class="panel">
  <div class="panel-head">
    <h2>Pricing configuration</h2>
    <span class="meta">PKT · applies to every new estimate</span>
  </div>
  <p class="muted" style="margin-top:0">
    One rule drives every fare estimate: base + per km + per minute, times the vehicle
    multiplier and any surge, floored at the minimum. Commission is the platform's cut.
  </p>
  <form method="post" action="fares.php">
    <?= csrf_field() ?>
    <?php foreach ($groups as $group => $fields): ?>
      <div class="form-section">
        <h2><?= e($group) ?></h2>
        <div class="form-grid">
          <?php foreach ($fields as $field => [$label, $step, $min, $max, $hint, $unit]): ?>
            <div class="field">
              <label for="<?= e($field) ?>"><?= e($label) ?></label>
              <?php if ($unit === ''): ?>
                <input id="<?= e($field) ?>" type="number" name="<?= e($field) ?>"
                       step="<?= e($step) ?>" min="<?= e($min) ?>"
                       <?= $max !== null ? 'max="' . e($max) . '"' : '' ?>
                       value="<?= e($rule[$field]) ?>" required>
              <?php else: ?>
                <div class="input-group">
                  <input id="<?= e($field) ?>" type="number" name="<?= e($field) ?>"
                         step="<?= e($step) ?>" min="<?= e($min) ?>"
                         <?= $max !== null ? 'max="' . e($max) . '"' : '' ?>
                         value="<?= e($rule[$field]) ?>" required>
                  <span class="suffix" aria-hidden="true"><?= e($unit) ?></span>
                </div>
              <?php endif; ?>
              <?php if ($hint !== ''): ?><div class="hint"><?= e($hint) ?></div><?php endif; ?>
            </div>
          <?php endforeach; ?>
        </div>
      </div>
    <?php endforeach; ?>
    <div class="form-actions">
      <button class="primary" type="submit">Save fare rules</button>
      <a class="btn" href="fares.php">Reset</a>
      <span class="muted">Changes apply to the next estimate immediately.</span>
    </div>
  </form>
</div>
<?php require __DIR__ . '/includes/footer.php'; ?>
