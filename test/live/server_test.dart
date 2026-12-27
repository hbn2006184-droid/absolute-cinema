// Asks the real account server a few things that need no account: flutter test test/live
import 'package:absolute_cinema/data/account_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final client = AccountClient();
  Matcher fails(AccountProblem p) => throwsA(isA<AccountException>().having((e) => e.problem, 'problem', p));
  final nobody = Session(access: 'x.y.z', refresh: 'nothing', until: DateTime(2100), user: 'x', email: '');

  test('a wrong code is called wrong', () => expectLater(client.enter('nobody@example.com', '000000'), fails(AccountProblem.badCode)));
  test('an unknown pass is not renewed', () => expectLater(client.renew(nobody), fails(AccountProblem.signedOut)));
  test('marks are closed without a pass', () => expectLater(client.pull(nobody, 0), fails(AccountProblem.signedOut)));
  test('subscriptions are closed without a pass', () => expectLater(client.subscriptions(nobody), fails(AccountProblem.signedOut)));
}
