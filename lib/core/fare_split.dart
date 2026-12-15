/// Splits a fare between the poster and their accepted companions.
///
/// When the status offers a fare split, the total is shared equally by
/// everyone in the car (poster + companions); otherwise the companion
/// pays their own way and the full estimate is suggested.
double suggestedFareShare({
  required double fare,
  required bool fareSplit,
  required int companionsAccepted,
}) {
  if (!fareSplit || fare <= 0) return fare;
  final people = companionsAccepted + 1;
  if (people < 2) return fare;
  return double.parse((fare / people).toStringAsFixed(2));
}
