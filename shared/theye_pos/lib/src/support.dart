/// How to reach 7VoidLabs when the software itself is the problem.
///
/// Deliberately separate from the company profile. Everything in
/// [PosProfile] belongs to the company that bought the product and is theirs
/// to change; this is the developer's own channel and is the same for every
/// install. A buyer who mistypes their own phone number in the setup wizard
/// must still be able to find out who to ask about it.
///
/// Plain constants and no transport: which of these a screen offers, and
/// whether it opens a mail client or just prints the address, is the
/// product's business. Only car_sales_system carries the machinery to
/// actually send (see its `DeveloperContact`), and this must not drag
/// `url_launcher` or `http` into every till that only wants to show a line of
/// text.
class TheyeSupport {
  TheyeSupport._();

  static const String email = 'support@7void.uk';
  static const String whatsApp = '+256704440740';
  static const String storeUrl = 'https://software.7void.uk';

  /// One line, for a settings footer or a dialog.
  static const String line = 'Support: $email';
}
