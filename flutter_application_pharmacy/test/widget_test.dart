import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_pharmacy/main.dart';
import 'package:flutter_application_pharmacy/screens/auth/supabase_signin_screen.dart';
import 'package:flutter_application_pharmacy/services/sensor/heart_rate_buffer_service.dart';

void main() {
  testWidgets('MedWay Application smoke test mounts AuthGate and SignIn screen', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump();

    expect(find.byType(SupabaseSignInScreen), findsOneWidget);
    expect(find.text('Welcome to MedWay'), findsOneWidget);
    expect(find.text('Explore in Demo / Preview Mode'), findsOneWidget);

    // Cancel pending buffer timer so flutter_test clean invariant passes
    heartRateBufferService.dispose();
  });
}
