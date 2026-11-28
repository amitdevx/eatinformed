import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('food startup preserves legacy session without activating it', () async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    final live = <String, dynamic>{'name': 'Legacy workout'};
    await Store.instance.save({'live': live, 'liveElapsed': 42, 'livePaused': true, 'liveStart': null});
    fit.session = null;
    fit.route = 'home';
    fit.loadFromStore(restoreFitnessSession: false);
    expect(fit.session, isNull);
    expect(fit.route, 'home');
    expect(fit.toJson()['live'], live);
    expect(fit.toJson()['liveElapsed'], 42);
    fit.resetAllData();
    expect(fit.toJson().containsKey('live'), isFalse);
  });
}
