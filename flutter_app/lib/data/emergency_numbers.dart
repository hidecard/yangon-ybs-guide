/// Myanmar emergency numbers (feature 36), shown in Settings with
/// one-tap dialing via the system dialer (`tel:` — the user still
/// confirms the call in the dialer, the app never calls directly).
class EmergencyNumber {
  final String labelMm;
  final String number;

  const EmergencyNumber(this.labelMm, this.number);

  Uri get dialUri => Uri(scheme: 'tel', path: number);
}

const List<EmergencyNumber> kEmergencyNumbers = [
  EmergencyNumber('ရဲ', '199'),
  EmergencyNumber('မီးသတ်', '191'),
  EmergencyNumber('လူနာတင် (Ambulance)', '192'),
];
