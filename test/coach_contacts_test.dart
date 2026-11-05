import 'package:best_u/constants/coach_contacts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('WhatsApp chat URL uses international digits and a prefilled message',
      () {
    final uri = whatsAppChatUri('+92 300 1234567')!;
    expect(uri.host, 'wa.me');
    expect(uri.path, '/923001234567');
    expect(uri.queryParameters['text'], contains('personal coaching'));
  });

  test('empty or invalid WhatsApp number does not create a broken link', () {
    expect(whatsAppChatUri(''), isNull);
    expect(whatsAppChatUri('123'), isNull);
  });

  test('Messenger opens the existing Best-U Facebook page inbox', () {
    expect(coachMessengerUrl, 'https://m.me/bestuinfo');
  });
}
