import 'package:control_core/control_core.dart';

import 'screens/home_screen.dart';

void main() => runControlApp(
      product: 'Supermarket',
      home: (_) => const HomeScreen(),
    );
