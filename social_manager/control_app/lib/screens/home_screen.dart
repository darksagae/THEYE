import 'package:flutter/material.dart';

import 'package:control_core/control_core.dart';

/// The social desk's control centre.
///
/// This product takes no money, keeps no journal and has no books, so there
/// is no takings tile and no Books tab — a trial balance of nought against
/// nought is a page pretending to be about money. What matters here is the
/// queue: what is waiting, and what has stuck.
///
/// There is no Connections tab either. `channels` holds the OAuth tokens that
/// let this product post on somebody's behalf, and it is deliberately absent
/// from the sync's allowlist — so a Connections tab could only ever show
/// nothing, and the Queue names a channel by number because no name for it
/// ever reaches the cloud.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Posts', Icons.article, '/api/control/posts'),
        ('Queue', Icons.schedule_send, '/api/control/schedule'),
        ('Performance', Icons.insights, '/api/control/metrics'),
        ('Media', Icons.perm_media, '/api/control/media'),
        ('Audit', Icons.history, '/api/control/audit'),
      ],
      // The portal returns nothing for this product — no journal, no
      // accounts, no expenses — so the dashboard says so rather than
      // rendering a row of noughts. The tabs are where the work is.
      tiles: (_) => const [],
    );
  }
}
