/// Set this to the coach's WhatsApp number in international format without
/// spaces or a leading plus sign (for example, `923001234567`).
const coachWhatsAppNumber = '923348934034';

const coachMessengerUrl = 'https://m.me/bestuinfo';

Uri? whatsAppChatUri(String phoneNumber) {
  final digits = phoneNumber.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 8 || digits.length > 15) return null;
  return Uri.https('wa.me', '/$digits', {
    'text': 'Hi, I would like personal coaching from Best-U.',
  });
}

Uri? get coachWhatsAppUri => whatsAppChatUri(coachWhatsAppNumber);
