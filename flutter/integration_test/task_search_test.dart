import 'package:integration_test/integration_test.dart';

import '../test/features/task_form_test.dart' as form;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  form.taskSearchTests();
}
