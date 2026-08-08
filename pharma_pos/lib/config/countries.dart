/// Country → currency, so the setup wizard can pick the currency by itself
/// once the buyer selects their country. Uganda first because that is the
/// home market; the rest of East Africa and the common trading partners
/// follow, then everything else alphabetically.
class Country {
  final String name;
  final String currencyCode;
  final String currencySymbol;
  final String dialCode;
  final List<String> cities;

  const Country(this.name, this.currencyCode, this.currencySymbol,
      this.dialCode, this.cities);
}

const List<Country> kCountries = [
  Country('Uganda', 'UGX', 'USh', '+256', [
    'Kampala',
    'Wakiso',
    'Mukono',
    'Entebbe',
    'Jinja',
    'Mbarara',
    'Gulu',
    'Lira',
    'Mbale',
    'Masaka',
    'Fort Portal',
    'Hoima',
    'Arua',
    'Soroti',
    'Kabale',
    'Tororo',
    'Iganga',
    'Kasese',
    'Mityana',
    'Mubende',
    'Bushenyi',
    'Ntungamo',
    'Kitgum',
    'Moroto',
    'Nebbi',
  ]),
  Country('Kenya', 'KES', 'KSh', '+254', [
    'Nairobi',
    'Mombasa',
    'Kisumu',
    'Nakuru',
    'Eldoret',
    'Thika',
    'Machakos',
    'Meru',
  ]),
  Country('Tanzania', 'TZS', 'TSh', '+255', [
    'Dar es Salaam',
    'Dodoma',
    'Arusha',
    'Mwanza',
    'Mbeya',
    'Tanga',
    'Morogoro',
  ]),
  Country('Rwanda', 'RWF', 'FRw', '+250', [
    'Kigali',
    'Butare',
    'Gisenyi',
    'Ruhengeri',
    'Musanze',
  ]),
  Country('Burundi', 'BIF', 'FBu', '+257', ['Bujumbura', 'Gitega', 'Ngozi']),
  Country('South Sudan', 'SSP', 'SSP', '+211', ['Juba', 'Wau', 'Malakal']),
  Country('DR Congo', 'CDF', 'FC', '+243', [
    'Kinshasa',
    'Lubumbashi',
    'Goma',
    'Bukavu',
    'Kisangani',
  ]),
  Country('Ethiopia', 'ETB', 'Br', '+251', ['Addis Ababa', 'Dire Dawa', 'Mekelle']),
  Country('Somalia', 'SOS', 'Sh.So.', '+252', ['Mogadishu', 'Hargeisa', 'Kismayo']),
  Country('Nigeria', 'NGN', '₦', '+234', ['Lagos', 'Abuja', 'Kano', 'Ibadan']),
  Country('Ghana', 'GHS', 'GH₵', '+233', ['Accra', 'Kumasi', 'Tamale']),
  Country('South Africa', 'ZAR', 'R', '+27', [
    'Johannesburg',
    'Cape Town',
    'Durban',
    'Pretoria',
  ]),
  Country('Zambia', 'ZMW', 'ZK', '+260', ['Lusaka', 'Kitwe', 'Ndola']),
  Country('United Kingdom', 'GBP', '£', '+44', ['London', 'Manchester', 'Birmingham']),
  Country('United States', 'USD', r'$', '+1', ['New York', 'Chicago', 'Houston']),
  Country('United Arab Emirates', 'AED', 'د.إ', '+971', ['Dubai', 'Abu Dhabi', 'Sharjah']),
  Country('India', 'INR', '₹', '+91', ['Mumbai', 'Delhi', 'Bengaluru', 'Chennai']),
  Country('China', 'CNY', '¥', '+86', ['Beijing', 'Shanghai', 'Guangzhou']),
];

Country? countryByName(String name) {
  for (final c in kCountries) {
    if (c.name.toLowerCase() == name.trim().toLowerCase()) return c;
  }
  return null;
}
