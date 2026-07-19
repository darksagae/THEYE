// Standard items for car import/sale invoices.
// Company identity now comes from the per-company profile created by the
// THEYE setup wizard — nothing is hardcoded to any one business.
import '../services/company/company_config.dart';

class StandardItems {
  static CompanyProfile get _p => CompanyConfig.instance.profile;

  // Company Information (from setup wizard)
  static String get companyName =>
      _p.companyName.isEmpty ? 'Your Company' : _p.companyName;
  static String get companyPhone1 => _p.phone1;
  static String get companyPhone2 => _p.phone2;
  static String get companyEmail => _p.email;
  static String get companyAddress => _p.addressLine;
  static String get companySocial => _p.socials.handle;
  static String get companyTagline => _p.tagline;

  // Standard Fees (UGX)
  static const double numberPlatesPrice = 714300.0; // Fixed price
  static const String numberPlatesName = 'Number Plates';
  static const String agencyFeesName = 'Agent Fees';
  static const String thirdPartyInsuranceName = 'Third Party';
  static const String clearanceFeeName = 'Clearance Mombasa (Arrange)';
  static const String taxesPayableName = 'Taxes Payable to URA';

  // Payment Receiver
  static String get paymentReceiverName => _p.bank.payee;

  // Bank Details (from setup wizard, in invoice order)
  static String get bankName => _p.bank.bankName;
  static String get bankBranch => _p.bank.bankAddress;
  static String get swiftCode => _p.bank.swiftCode;
  static String get accountNameUGX => _p.bank.accountNameUgx;
  static String get accountNumberUGX => _p.bank.accountNumberUgx;
  static String get accountNameUSD => _p.bank.accountNameUsd;
  static String get accountNumberUSD => _p.bank.accountNumberUsd;

  // Mobile Money
  static String get mobileMoneyName => _p.bank.mobileMoneyName;
  static String get mobileMoneyNumber => _p.bank.mobileMoneyNumber;

  // Default Exchange Rate (can be updated per invoice)
  static const double defaultExchangeRate = 3834.56; // USD to UGX
}
