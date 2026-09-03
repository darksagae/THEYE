import 'package:control_core/control_core.dart';

import 'screens/home_screen.dart';

void main() => runControlApp(
      product: 'Pharmacy',
      // The one control app on the light treatment. Named rather than
      // inherited so it survives somebody tidying the estate into line.
      theme: ControlTheme.paper,
      home: (_) => const HomeScreen(),
    );
