<?php
/**
 * Landing page for the Safar backend host.
 *
 * The directory index may resolve to index.php before index.html, so this
 * entry point serves the real landing page instead of a placeholder.
 */
declare(strict_types=1);
header('Content-Type: text/html; charset=utf-8');
readfile(__DIR__ . '/index.html');
