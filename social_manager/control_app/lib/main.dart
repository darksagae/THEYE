import 'package:control_core/control_core.dart';

import 'screens/home_screen.dart';

void main() => runControlApp(
      product: 'Social',
      home: (_) => const HomeScreen(),
    );
