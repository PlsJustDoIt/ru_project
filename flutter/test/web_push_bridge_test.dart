import 'package:flutter_test/flutter_test.dart';
import 'package:ru_project/services/push/web_push_bridge.dart';

void main() {
  test('lit la notification depuis l\'URL ouverte par le service worker', () {
    expect(
      pushDataFromUri(Uri.parse(
          'https://ru.leomaugeri.fr/?push=message&room=a_b&sender=a#/')),
      {'type': 'message', 'roomName': 'a_b', 'senderId': 'a'},
    );
    expect(pushDataFromUri(Uri.parse('https://x.fr/?push=friend_request')),
        {'type': 'friend_request'});
    expect(pushDataFromUri(Uri.parse('https://x.fr/?autre=1')), isNull);
  });

  test('retire ses paramètres de l\'URL et garde le reste', () {
    expect(
      uriWithoutPushData(Uri.parse(
              'https://x.fr/?a=1&push=message&room=a_b&sender=a#/'))
          .toString(),
      'https://x.fr/?a=1#/',
    );
    expect(uriWithoutPushData(Uri.parse('https://x.fr/?push=message#/')).toString(),
        'https://x.fr/#/');
  });
}
