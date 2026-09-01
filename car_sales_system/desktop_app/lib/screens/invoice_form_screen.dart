import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/ura_vehicle.dart';
import 'pdf_management_screen.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/customer.dart';
import '../models/invoice.dart';
import '../models/invoice_type.dart';
import '../services/tax_calculator_service.dart';
import '../widgets/ura_lookup_widget.dart';
import '../services/enhanced_ura_lookup_service.dart';
// duplicate imports removed
import '../widgets/glass_container.dart';
import '../providers/invoice_provider.dart';
import '../providers/customer_provider.dart';
import '../providers/payment_provider.dart';
import '../services/invoice_service.dart';
import '../services/date_service.dart';
import 'invoice_detail_screen.dart';

import '../services/customer_service.dart';
import '../utils/email_display.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theye_ui/theme.dart';
import 'dart:async';

class InvoiceFormScreen extends StatefulWidget {
  final Customer? customer;
  final Invoice? invoice;
  final InvoiceType type;

  const InvoiceFormScreen({
    Key? key,
    this.customer,
    this.invoice,
    this.type = InvoiceType.invoice,
  }) : super(key: key);

  @override
  State<InvoiceFormScreen> createState() => _InvoiceFormScreenState();
}

class _InvoiceFormScreenState extends State<InvoiceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();

  // Form controllers
  final _customerNameController = TextEditingController();
  final _customerEmailController = TextEditingController();
  final _customerPhoneController = TextEditingController();
  final _customerAddressController = TextEditingController();
  final _vehicleDescriptionController = TextEditingController();
  final _quantityController = TextEditingController(text: '1');
  final _unitPriceController = TextEditingController();
  final _exchangeRateController = TextEditingController(text: '3834.56');
  final _notesController = TextEditingController();
  final _snVerificationController = TextEditingController();
  final _chassisNoController = TextEditingController();
  final _modelController = TextEditingController();
  final _modelSuffixController = TextEditingController();

  // Phase 1 (Upfront) fee inputs
  final _cfMombasaController = TextEditingController(text: '0');
  final _clearanceMsaToKlaController = TextEditingController(text: '0');
  final _cfKampalaController = TextEditingController(text: '0');
  // TT is computed: 40 × CIF(USD), the dealership's own formula; still
  // editable via override if needed
  final _ttOverrideController = TextEditingController(text: '');
  final _exchangeRatePhase1Controller = TextEditingController(text: '3834.56');
  final _taxReasonController = TextEditingController(text: '');

  // Phase 2 (Settlement) fee inputs
  final _numberPlateController = TextEditingController(text: '714300');
  final _thirdPartyInsuranceController = TextEditingController(text: '70000');
  final _agentFeesController = TextEditingController(text: '400000');
  final _registrationProcessController = TextEditingController(text: '2667300');
  final _registrationFeeController = TextEditingController(text: '1500000');
  // Optional Kenya IDF / Infrastructure / Stamp / Reg Form (technical pane)
  final _idfController = TextEditingController(text: '0');
  final _infrastructureLevyController = TextEditingController(text: '0');
  final _stampDutyController = TextEditingController(text: '18000');
  final _regFormController = TextEditingController(text: '35000');

  // Date controllers with auto-fill functionality
  final _invoiceDateController = TextEditingController();
  final _dueDateController = TextEditingController();
  DateTime? _currentInternetDate;

  // Vehicle details
  String? _selectedMake;
  String? _selectedModel;
  int? _selectedYear;
  int? _selectedEngineCC;
  double? _selectedCifUSD;
  String? _selectedSerialNumber;
  String _selectedFuelType = 'Petrol'; // Default fuel type
  String _selectedTransmission = 'Automatic'; // Default transmission
  String _selectedColor = 'White'; // Default color
  bool _isCustomColor = false;
  final TextEditingController _customColorController = TextEditingController();
  String _selectedCountryCode = 'JP'; // Default Japan
  
  // Fuel type options
  static const List<String> _fuelTypeOptions = [
    'Petrol',
    'Diesel',
    'Hybrid Petrol',
    'Hybrid Diesel',
    'Electric (EV)',
  ];
  
  // Transmission options
  static const List<String> _transmissionOptions = [
    'Automatic',
    'Manual',
    'Auto/Manual',
    'CVT',
    'DCT',
    'Semi-Auto',
    'Sport AT',
    'Unspecified',
  ];

  // Vehicle type options (four categories)
  static const List<String> _vehicleTypeOptions = [
    'Car',
    'Trucks & Cabins',
    '7 Tonne Trucks',
    'Tractor Heads and 20>'
  ];

  // Common car colors (basic set)
  static const List<String> _colorOptions = [
    'White', 'Black', 'Silver', 'Gray', 'Blue', 'Red', 'Green', 'Brown', 'Gold', 'Orange', 'Yellow'
  ];

  // Country of origin options (code -> label)
  static const List<Map<String, String>> _countryOptions = [
    {'code': 'JP', 'label': 'Japan (JP)'},
    {'code': 'AU', 'label': 'Australia (AU)'},
    {'code': 'TH', 'label': 'Thailand (TH)'},
    {'code': 'IN', 'label': 'India (IN)'},
    {'code': 'DE', 'label': 'Germany (DE)'},
    {'code': 'IT', 'label': 'Italy (IT)'},
    {'code': 'US', 'label': 'United States (US)'},
    {'code': 'GB', 'label': 'United Kingdom (GB/UK)'},
    {'code': 'NL', 'label': 'Netherlands (NL)'},
    {'code': 'SE', 'label': 'Sweden (SE)'},
    {'code': 'CN', 'label': 'China (CN)'},
    {'code': 'ZA', 'label': 'South Africa (ZA)'},
    {'code': 'KE', 'label': 'Kenya (KE)'},
    {'code': 'CA', 'label': 'Canada (CA)'},
    {'code': 'FR', 'label': 'France (FR)'},
    {'code': 'AE', 'label': 'United Arab Emirates (AE)'},
    {'code': 'KR', 'label': 'South Korea (KR)'},
    {'code': 'ES', 'label': 'Spain (ES)'},
    {'code': 'AT', 'label': 'Austria (AT)'},
    {'code': 'CH', 'label': 'Switzerland (CH)'},
    {'code': 'BE', 'label': 'Belgium (BE)'},
    {'code': 'BR', 'label': 'Brazil (BR)'},
    {'code': 'MX', 'label': 'Mexico (MX)'},
    {'code': 'RU', 'label': 'Russia (RU)'},
    {'code': 'SG', 'label': 'Singapore (SG)'},
  ];
  
  // Customer-choice controls for tax logic
  String _selectedVehicleClass = 'Car'; // Car, Light Truck, Medium Truck, Heavy Truck, Tractor Head
  double? _selectedTonnage; // for trucks

  // Tax calculation
  TaxCalculationResult? _taxResult;
  bool _isCalculatingTax = false;
  
  // Quick actions loading states
  bool _isPreviewing = false;
  // Computed statutory values (from CV) for totals
  double _computedCv = 0.0;
  double _computedIdf = 0.0;
  double _computedImportDuty = 0.0;
  double _computedVatBase = 0.0;
  double _computedVat = 0.0;
  double _computedWht = 0.0;
  double _computedInfra = 0.0;
  double _computedEnvLevy = 0.0;
  // Customizable percentage inputs for non-Car selections
  final _importDutyPctController = TextEditingController(text: '25');
  final _envLevyPctController = TextEditingController(text: '50');

  // Phase 1 toggles
  bool _tickCfMombasa = true;
  bool _tickClearance = false;
  bool _tickCfKampala = false;
  bool _includePhaseTwo = false;
  /// Include tax to URA in invoice. Default true (always ticked).
  bool _includeTaxToUra = true;
  /// Duty-free: only registration fee, stamp duty, and reg form (no import/VAT/levy taxes).
  bool _dutyFree = false;
  static const String _defaultNumberPlates = '714300';
  static const String _defaultThirdPartyInsurance = '70000';
  static const String _defaultAgentFees = '400000';
  
  // Exchange rate locks
  bool _isExchangeRateLocked = true; // Locked by default
  bool _isExchangeRatePhase1Locked = true; // Locked by default
  
  // S/N Verification
  final _enhancedService = EnhancedUraLookupService();
  UraVehicleValidationResult? _snVerificationResult;
  bool _isVerifyingSN = false;

  @override
  void initState() {
    super.initState();
    _initializeForm();
    _setupDynamicConversion();
    _setupExchangeRateListener();
    // Load lock states first, then locked values will be restored
    _loadExchangeRateLockStates().then((_) {
      // After loading lock states, ensure locked values are applied
      if (mounted) {
        _loadExchangeRates();
      }
    });
  }
  
  // Load exchange rate lock states and locked values from SharedPreferences
  Future<void> _loadExchangeRateLockStates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      setState(() {
        _isExchangeRateLocked = prefs.getBool('exchange_rate_locked') ?? true;
        _isExchangeRatePhase1Locked = prefs.getBool('exchange_rate_phase1_locked') ?? true;
        
        // If locked, restore the saved values
        if (_isExchangeRateLocked) {
          final savedRate = prefs.getDouble('locked_exchange_rate');
          if (savedRate != null) {
            _exchangeRateController.text = savedRate.toStringAsFixed(2);
          } else {
            // First time locking, save current value as default
            final currentRate = double.tryParse(_exchangeRateController.text) ?? 3834.56;
            _exchangeRateController.text = currentRate.toStringAsFixed(2);
            prefs.setDouble('locked_exchange_rate', currentRate);
          }
        }
        
        if (_isExchangeRatePhase1Locked) {
          final savedPhase1Rate = prefs.getDouble('locked_exchange_rate_phase1');
          if (savedPhase1Rate != null) {
            _exchangeRatePhase1Controller.text = savedPhase1Rate.toStringAsFixed(2);
          } else {
            // First time locking, save current value as default
            final currentPhase1Rate = double.tryParse(_exchangeRatePhase1Controller.text) ?? 3834.56;
            _exchangeRatePhase1Controller.text = currentPhase1Rate.toStringAsFixed(2);
            prefs.setDouble('locked_exchange_rate_phase1', currentPhase1Rate);
          }
        }
      });
    } catch (e) {
      print('Error loading exchange rate lock states: $e');
    }
  }
  
  // Save exchange rate lock states and values to SharedPreferences
  Future<void> _saveExchangeRateLockStates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('exchange_rate_locked', _isExchangeRateLocked);
      await prefs.setBool('exchange_rate_phase1_locked', _isExchangeRatePhase1Locked);
      
      // When locking, save the current values
      if (_isExchangeRateLocked) {
        final currentRate = double.tryParse(_exchangeRateController.text) ?? 3834.56;
        await prefs.setDouble('locked_exchange_rate', currentRate);
        // Update the controller to ensure it's set to the saved value
        _exchangeRateController.text = currentRate.toStringAsFixed(2);
      }
      
      if (_isExchangeRatePhase1Locked) {
        final currentPhase1Rate = double.tryParse(_exchangeRatePhase1Controller.text) ?? 3834.56;
        await prefs.setDouble('locked_exchange_rate_phase1', currentPhase1Rate);
        // Update the controller to ensure it's set to the saved value
        _exchangeRatePhase1Controller.text = currentPhase1Rate.toStringAsFixed(2);
      }
    } catch (e) {
      print('Error saving exchange rate lock states: $e');
    }
  }
  
  // Toggle exchange rate lock
  void _toggleExchangeRateLock() async {
    setState(() {
      _isExchangeRateLocked = !_isExchangeRateLocked;
    });
    
    if (_isExchangeRateLocked) {
      // When locking, save the current value
      final currentRate = double.tryParse(_exchangeRateController.text) ?? 3834.56;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('locked_exchange_rate', currentRate);
      // Set to saved value
      setState(() {
        _exchangeRateController.text = currentRate.toStringAsFixed(2);
      });
    }
    
    await _saveExchangeRateLockStates();
  }
  
  // Toggle Phase 1 exchange rate lock
  void _toggleExchangeRatePhase1Lock() async {
    setState(() {
      _isExchangeRatePhase1Locked = !_isExchangeRatePhase1Locked;
    });
    
    if (_isExchangeRatePhase1Locked) {
      // When locking, save the current value
      final currentPhase1Rate = double.tryParse(_exchangeRatePhase1Controller.text) ?? 3834.56;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('locked_exchange_rate_phase1', currentPhase1Rate);
      // Set to saved value
      setState(() {
        _exchangeRatePhase1Controller.text = currentPhase1Rate.toStringAsFixed(2);
      });
    }
    
    await _saveExchangeRateLockStates();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Start periodic refresh of exchange rates (every 5 seconds to catch updates quickly)
    _exchangeRateRefreshTimer?.cancel();
    _exchangeRateRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) {
        _loadExchangeRates();
      }
    });
    // Also load immediately
    _loadExchangeRates();
  }
  
  @override
  void didUpdateWidget(InvoiceFormScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Reload exchange rates when widget is updated
    _loadExchangeRates(forceUpdate: true);
  }

  void _setupDynamicConversion() {
    // Add listeners for dynamic USD to UGX conversion
    _cfMombasaController.addListener(_updateCfMombasaConversion);
    _cfKampalaController.addListener(_updateCfKampalaConversion);
    _clearanceMsaToKlaController.addListener(_updateClearanceConversion);
    _exchangeRatePhase1Controller.addListener(_updateAllConversions);
  }

  void _setupExchangeRateListener() {
    // Add listener for exchange rate changes to update UI
    _exchangeRateController.addListener(() {
      setState(() {
        // This will trigger a rebuild and update the exchange rate display
      });
    });
  }

  void _updateCfMombasaConversion() {
    if (_tickCfMombasa) {
      setState(() {
        // Trigger rebuild to update UGX display
      });
    }
  }

  void _updateCfKampalaConversion() {
    if (_tickCfKampala) {
      setState(() {
        // Trigger rebuild to update UGX display
      });
    }
  }

  void _updateClearanceConversion() {
    if (_tickClearance) {
      setState(() {
        // Trigger rebuild to update UGX display
      });
    }
  }

  void _updateAllConversions() {
    setState(() {
      // Trigger rebuild to update all UGX displays
    });
  }

  List<InvoiceItem> _buildInvoiceItems() {
    final List<InvoiceItem> items = [];
    final rateTax = double.tryParse(_exchangeRateController.text) ?? 0.0;
    final ratePhase1 = double.tryParse(_exchangeRatePhase1Controller.text) ?? rateTax;

    // CIF item (USD/UGX reference)
    if ((_selectedCifUSD ?? 0) > 0) {
      items.add(InvoiceItem(
        productName: 'CIF (${_selectedMake ?? ''} ${_selectedModel ?? ''} ${_selectedYear ?? ''})',
        description: 'Customs value reference',
        price: (_selectedCifUSD ?? 0) * rateTax,
        quantity: 1,
        taxRate: 0,
        discount: 0,
      ));
    }

    // Phase 1 items - include all selected options
    if (_tickCfMombasa) {
      final cfMsaUsd = double.tryParse(_cfMombasaController.text) ?? 0.0;
      if (cfMsaUsd > 0) {
        items.add(InvoiceItem(
          productName: 'C&F Mombasa',
          description: 'C&F Mombasa (Japan → Mombasa)',
          price: cfMsaUsd * ratePhase1,
          quantity: 1,
          taxRate: 0,
          discount: 0,
        ));
      }
    }
    
    if (_tickClearance) {
      final clearanceUsd = double.tryParse(_clearanceMsaToKlaController.text) ?? 0.0;
      if (clearanceUsd > 0) {
        items.add(InvoiceItem(
          productName: 'Clearance Mombasa → Kampala',
          description: 'Clearance Mombasa to Kampala',
          price: clearanceUsd * ratePhase1,
          quantity: 1,
          taxRate: 0,
          discount: 0,
        ));
      }
    }
    
    if (_tickCfKampala) {
      final cfKlaUsd = double.tryParse(_cfKampalaController.text) ?? 0.0;
      if (cfKlaUsd > 0) {
        items.add(InvoiceItem(
          productName: 'C&F Kampala',
          description: 'C&F Kampala (Japan → Kampala)',
          price: cfKlaUsd * ratePhase1,
          quantity: 1,
          taxRate: 0,
          discount: 0,
        ));
      }
    }
    
    // TT Charges (always included)
    final ttUsdFixed = 40.0;
    final ttUsdOverride = double.tryParse(_ttOverrideController.text) ?? 0.0;
    final ttUsd = ttUsdOverride > 0 ? ttUsdOverride : ttUsdFixed;
    if (ttUsd > 0) {
      items.add(InvoiceItem(
        productName: 'TT Charges',
        description: 'TT Charges',
        price: ttUsd * ratePhase1,
        quantity: 1,
        taxRate: 0,
        discount: 0,
      ));
    }

    // URA taxes or duty-free fees
    final ura = _phaseTwoUraTaxesTotal();
    if (ura > 0) {
      items.add(InvoiceItem(
        productName: _dutyFree ? 'Duty fees' : 'Taxes payable to URA',
        description: _dutyFree
            ? 'Registration Fee, Stamp Duty, Registration Form'
            : 'Import Duty, VAT, WHT, Environmental & Infrastructure Levy, IDF, Stamp, Reg Form',
        price: ura,
        quantity: 1,
        taxRate: 0,
        discount: 0,
      ));
    }

    if (_includePhaseTwo) {
      final plates = double.tryParse(_numberPlateController.text) ?? 714300.0;
      final insurance = double.tryParse(_thirdPartyInsuranceController.text) ?? 0.0;
      final agent = double.tryParse(_agentFeesController.text) ?? 400000.0;

      if (plates > 0) {
        items.add(InvoiceItem(
          productName: 'Number Plates',
          description: 'Registration plates fee',
          price: plates,
          quantity: 1,
          taxRate: 0,
          discount: 0,
        ));
      }
      if (insurance > 0) {
        items.add(InvoiceItem(
          productName: '3rd Party Insurance',
          description: 'Mandatory third-party insurance',
          price: insurance,
          quantity: 1,
          taxRate: 0,
          discount: 0,
        ));
      }
      if (agent > 0) {
        items.add(InvoiceItem(
          productName: 'Agent Fees (Registration)',
          description: 'Registration agent fees',
          price: agent,
          quantity: 1,
          taxRate: 0,
          discount: 0,
        ));
      }
    }

    return items;
  }

  void _initializeForm() {
    if (widget.customer != null) {
      _customerNameController.text = widget.customer!.name;
      final rawEmail = widget.customer!.email;
      _customerEmailController.text = isRealCustomerEmail(rawEmail) ? rawEmail : '';
      _customerPhoneController.text = widget.customer!.phone;
      final rawAddr = widget.customer!.address;
      _customerAddressController.text = rawAddr.trim().isEmpty ? '' : rawAddr;
    }

    if (widget.invoice != null) {
      // Pre-fill invoice data if editing
      _selectedMake = widget.invoice!.vehicleMake.isNotEmpty ? widget.invoice!.vehicleMake : null;
      _selectedModel = widget.invoice!.vehicleModel.isNotEmpty ? widget.invoice!.vehicleModel : null;
      _modelController.text = widget.invoice!.vehicleModel;
      _modelSuffixController.text = widget.invoice!.vehicleModelSuffix;
      _vehicleDescriptionController.text = '${widget.invoice!.vehicleMake} ${widget.invoice!.vehicleModel} (${widget.invoice!.vehicleYear})';
      _quantityController.text = '1';
      _unitPriceController.text = widget.invoice!.carPriceUSD.toString();
      _notesController.text = widget.invoice!.notes;
      _chassisNoController.text = widget.invoice!.chassisNo;
      
      // Pre-fill dates from existing invoice
      _invoiceDateController.text = DateFormat('yyyy-MM-dd').format(widget.invoice!.invoiceDate);
      _dueDateController.text = DateFormat('yyyy-MM-dd').format(widget.invoice!.dueDate);
      _includePhaseTwo = (widget.invoice!.secondInstallmentUGX > 0) ||
          (widget.invoice!.taxesURA > 0) ||
          (widget.invoice!.numberPlatesFee > 0) ||
          (widget.invoice!.thirdPartyInsurance > 0) ||
          (widget.invoice!.agencyFees > 0);
      _includeTaxToUra = widget.invoice!.taxesURA > 0 && !widget.invoice!.dutyFree;
      _dutyFree = widget.invoice!.dutyFree ||
          widget.invoice!.notes.toLowerCase().contains('duty free: yes');
      if (_dutyFree) _includeTaxToUra = false;
      if (_includePhaseTwo) {
        final numberPlates = widget.invoice!.numberPlatesFee > 0
            ? widget.invoice!.numberPlatesFee
            : 714300.0;
        final insurance = widget.invoice!.thirdPartyInsurance > 0
            ? widget.invoice!.thirdPartyInsurance
            : 70000.0;
        final agent = widget.invoice!.agencyFees > 0
            ? widget.invoice!.agencyFees
            : 400000.0;
        _numberPlateController.text = numberPlates.toStringAsFixed(0);
        _thirdPartyInsuranceController.text = insurance.toStringAsFixed(0);
        _agentFeesController.text = agent.toStringAsFixed(0);
      } else {
        _numberPlateController.clear();
        _thirdPartyInsuranceController.clear();
        _agentFeesController.clear();
      }
    } else {
      // Auto-fill dates for new invoice
      _autoFillDates();
      _setPhaseTwoInclusion(_tickClearance || _tickCfKampala);
    }

    // Ensure default fees are set (survive hot reloads)
    // If empty or zero, force defaults
    final regFeeInit = double.tryParse(_registrationFeeController.text.trim()) ?? 0.0;
    final stampInit = double.tryParse(_stampDutyController.text.trim()) ?? 0.0;
    final regFormInit = double.tryParse(_regFormController.text.trim()) ?? 0.0;
    
    if (regFeeInit <= 0) _registrationFeeController.text = '1500000';
    if (stampInit <= 0) _stampDutyController.text = '18000';
    if (regFormInit <= 0) _regFormController.text = '35000';
    
    // Load exchange rates from SharedPreferences
    _loadExchangeRates();
  }

  Timer? _exchangeRateRefreshTimer;
  
  /// Load exchange rates from SharedPreferences
  Future<void> _loadExchangeRates({bool forceUpdate = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      
      // If rates are locked, use the locked values instead of auto-updating
      if (_isExchangeRateLocked && !forceUpdate) {
        final lockedRate = prefs.getDouble('locked_exchange_rate');
        if (lockedRate != null) {
          setState(() {
            _exchangeRateController.text = lockedRate.toStringAsFixed(2);
          });
          print('🔒 Using locked exchange rate: $lockedRate');
        }
      }
      
      if (_isExchangeRatePhase1Locked && !forceUpdate) {
        final lockedPhase1Rate = prefs.getDouble('locked_exchange_rate_phase1');
        if (lockedPhase1Rate != null) {
          setState(() {
            _exchangeRatePhase1Controller.text = lockedPhase1Rate.toStringAsFixed(2);
          });
          print('🔒 Using locked Phase 1 exchange rate: $lockedPhase1Rate');
        }
      }
      
      // Only auto-update if rates are unlocked
      if (_isExchangeRateLocked && _isExchangeRatePhase1Locked && !forceUpdate) {
        // Both are locked, don't auto-update
        return;
      }
      
      // Debug: Check what's in SharedPreferences
      final savedTaxRate = prefs.getDouble('exchange_rate_tax');
      final savedPhase1Rate = prefs.getDouble('exchange_rate_phase1');
      final savedGenericRate = prefs.getDouble('exchange_rate');
      final lastUpdateStr = prefs.getString('exchange_rate_updated');
      
      print('💰 [Invoice Form] Checking exchange rates from SharedPreferences:');
      print('   exchange_rate_tax: $savedTaxRate');
      print('   exchange_rate_phase1: $savedPhase1Rate');
      print('   exchange_rate: $savedGenericRate');
      print('   last_updated: $lastUpdateStr');
      
      final currentTaxStr = _exchangeRateController.text.trim();
      final currentPhase1Str = _exchangeRatePhase1Controller.text.trim();
      
      print('   Current form values - Tax: $currentTaxStr, Phase1: $currentPhase1Str');
      
      // Get the last update time to detect remote updates
      bool ratesWereRecentlyUpdated = false;
      
      if (lastUpdateStr != null) {
        try {
          final lastUpdate = DateTime.parse(lastUpdateStr);
          final now = DateTime.now();
          final diffMinutes = now.difference(lastUpdate).inMinutes;
          final diffSeconds = now.difference(lastUpdate).inSeconds;
          // If updated within last 5 minutes, it's likely from remote command - always apply
          if (diffMinutes < 5) {
            ratesWereRecentlyUpdated = true;
            print('💰 Exchange rates were recently updated ($diffSeconds seconds ago), applying defaults...');
          } else {
            print('   Last update was $diffMinutes minutes ago (not recent)');
          }
        } catch (e) {
          print('⚠️ Error parsing update timestamp: $e');
        }
      } else {
        print('   No update timestamp found');
      }
      
      // Load tax rate (only if not locked)
      if (!_isExchangeRateLocked) {
        final taxRate = savedTaxRate ?? savedGenericRate ?? 3834.56;
        final taxRateStr = taxRate.toStringAsFixed(2);
        
        // Always apply saved rates if:
        // 1. Force update requested
        // 2. Rates were recently updated (within 5 minutes) - always apply admin defaults
        // 3. Current values are the hardcoded defaults
        // 4. Saved rates exist and are different from current
        bool shouldUpdateTax = forceUpdate || 
                               ratesWereRecentlyUpdated || 
                               currentTaxStr.isEmpty ||
                               currentTaxStr == '3834.56' ||
                               (prefs.containsKey('exchange_rate_tax') && taxRateStr != currentTaxStr);
        
        print('   Should update Tax: $shouldUpdateTax');
        
        if (shouldUpdateTax) {
          setState(() {
            _exchangeRateController.text = taxRateStr;
          });
          print('✅ Applied default Tax Exchange Rate: $taxRateStr (was: $currentTaxStr)');
        } else {
          print('   Skipping Tax rate update (current: $currentTaxStr, saved: $taxRateStr)');
        }
      }
      
      // Load phase 1 rate (only if not locked)
      if (!_isExchangeRatePhase1Locked) {
        final phase1Rate = savedPhase1Rate ?? savedTaxRate ?? savedGenericRate ?? 3834.56;
        final phase1RateStr = phase1Rate.toStringAsFixed(2);
        
        bool shouldUpdatePhase1 = forceUpdate || 
                                  ratesWereRecentlyUpdated || 
                                  currentPhase1Str.isEmpty ||
                                  currentPhase1Str == '3834.56' ||
                                  (prefs.containsKey('exchange_rate_phase1') && phase1RateStr != currentPhase1Str);
        
        print('   Should update Phase1: $shouldUpdatePhase1');
        
        if (shouldUpdatePhase1) {
          setState(() {
            _exchangeRatePhase1Controller.text = phase1RateStr;
          });
          print('✅ Applied default Phase 1 Exchange Rate: $phase1RateStr (was: $currentPhase1Str)');
        } else {
          print('   Skipping Phase1 rate update (current: $currentPhase1Str, saved: $phase1RateStr)');
        }
      }
      
      // Trigger UI update
      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      print('⚠️ Error loading exchange rates: $e');
      print('⚠️ Stack trace: ${StackTrace.current}');
      // Keep default values if loading fails
    }
  }

  DateTime _addWorkingDays(DateTime startDate, int workingDays) {
    var date = startDate;
    var addedDays = 0;

    while (addedDays < workingDays) {
      date = date.add(const Duration(days: 1));
      final isWeekend = date.weekday == DateTime.saturday || date.weekday == DateTime.sunday;
      if (!isWeekend) {
        addedDays++;
      }
    }

    return date;
  }

  int _environmentalReferenceYear() {
    final invoiceDate = DateTime.tryParse(_invoiceDateController.text);
    return invoiceDate?.year ?? DateTime.now().year;
  }

  int _environmentalCutoffYear() {
    return _environmentalReferenceYear() - 10;
  }

  bool _isEnvironmentalLevyApplicable([int? vehicleYear]) {
    final year = vehicleYear ?? _selectedYear;
    if (year == null || year <= 0) {
      return false;
    }
    return year <= _environmentalCutoffYear();
  }

  /// Normalizes [_selectedVehicleClass] to one of the source workbook's four
  /// tax categories. There are two vehicle-class pickers in this screen
  /// using two different label sets for the same underlying idea
  /// ('Trucks & Cabins' / '7 Tonne Trucks' / 'Tractor Heads and 20>' in
  /// one, 'Light Truck' / 'Medium Truck' / 'Heavy Truck' / 'Tractor Head'
  /// / 'Double/Single Cabin' in the other) -- this maps either one to a
  /// single canonical category so the tax math is consistent regardless
  /// of which picker was actually used.
  String _vehicleTaxCategory() {
    switch (_selectedVehicleClass) {
      case 'Car':
        return 'car';
      case 'Trucks & Cabins':
      case 'Light Truck':
      case 'Double/Single Cabin':
        return 'trucksAndCabins'; // Excel: "Trucks & Cabins" sheet
      case '7 Tonne Trucks':
      case 'Medium Truck':
        return 'sevenTonne'; // Excel: "7 TONNE TRUCKS" sheet
      case 'Tractor Heads and 20>':
      case 'Heavy Truck':
      case 'Tractor Head':
        return 'tractorHeadsAnd20Plus'; // Excel: "TRACTOR HEADS AND 20>" sheet
      default:
        return 'car';
    }
  }

  /// Sets sensible defaults for the editable duty/levy/reg-fee fields
  /// whenever the vehicle class changes, matching the source workbook's
  /// per-category rates exactly. Staff can still type over any of these.
  void _applyVehicleTaxCategoryDefaults() {
    final category = _vehicleTaxCategory();
    final isYearApplicable = _isEnvironmentalLevyApplicable();

    switch (category) {
      case 'car':
        _importDutyPctController.text = '25';
        _envLevyPctController.text = isYearApplicable ? '50' : '0';
        _registrationFeeController.text = '1500000';
        break;
      case 'trucksAndCabins':
        _importDutyPctController.text = '25';
        _envLevyPctController.text = '20'; // flat, not year-gated (Excel: "All trucks pay 20% Surcharge")
        _registrationFeeController.text = '1500000';
        break;
      case 'sevenTonne':
        _importDutyPctController.text = '10';
        _envLevyPctController.text = '20';
        _registrationFeeController.text = '1250000';
        break;
      case 'tractorHeadsAnd20Plus':
        _importDutyPctController.text = '0';
        _envLevyPctController.text = '20';
        _registrationFeeController.text = '1250000';
        break;
    }
  }

  void _setPhaseTwoInclusion(bool include) {
    _includePhaseTwo = include;
    if (_includePhaseTwo) {
      _numberPlateController.text = _defaultNumberPlates;
      _thirdPartyInsuranceController.text = _defaultThirdPartyInsurance;
      _agentFeesController.text = _defaultAgentFees;
    } else {
      _numberPlateController.clear();
      _thirdPartyInsuranceController.clear();
      _agentFeesController.clear();
    }
  }

  void _applyPhaseTwoDefaultFromSelections() {
    _setPhaseTwoInclusion(_tickClearance || _tickCfKampala);
  }

  /// Auto-fill dates using internet date service with fallback to local date
  Future<void> _autoFillDates() async {
    try {
      // Try to get internet date first
      _currentInternetDate = await DateService.getCurrentDate();
      
      // Set invoice date to current internet date
      _invoiceDateController.text = DateFormat('yyyy-MM-dd').format(_currentInternetDate!);
      
      // Set due date to 5 working days from invoice date
      final dueDate = _addWorkingDays(_currentInternetDate!, 5);
      _dueDateController.text = DateFormat('yyyy-MM-dd').format(dueDate);
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Dates auto-filled with internet date'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 3),
          ),
        );
      }

    } catch (e) {
      // Fallback to local date
      final localDate = DateTime.now();
      _currentInternetDate = localDate;
      
      _invoiceDateController.text = DateFormat('yyyy-MM-dd').format(localDate);
      final dueDate = _addWorkingDays(localDate, 5);
      _dueDateController.text = DateFormat('yyyy-MM-dd').format(dueDate);
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Using local date (internet unavailable)'),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 3),
          ),
        );
      }
    } finally {
      // No loading indicator required for fixed invoice date flow.
    }
  }

  /// Select due date using date picker
  Future<void> _selectDueDate() async {
    final currentDueDate = _dueDateController.text.isNotEmpty 
        ? DateTime.tryParse(_dueDateController.text) 
        : _addWorkingDays(_currentInternetDate ?? DateTime.now(), 5);
    
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: currentDueDate ?? _addWorkingDays(_currentInternetDate ?? DateTime.now(), 5),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Colors.orange,
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
    );

    if (selectedDate != null) {
      _dueDateController.text = DateFormat('yyyy-MM-dd').format(selectedDate);
    }
  }

  @override
  void dispose() {
    _exchangeRateRefreshTimer?.cancel();
    _customerNameController.dispose();
    _customerEmailController.dispose();
    _customerPhoneController.dispose();
    _customerAddressController.dispose();
    _vehicleDescriptionController.dispose();
    _quantityController.dispose();
    _unitPriceController.dispose();
    _notesController.dispose();
    _snVerificationController.dispose();
    _chassisNoController.dispose();
    _invoiceDateController.dispose();
    _dueDateController.dispose();
    _cfMombasaController.dispose();
    _clearanceMsaToKlaController.dispose();
    _cfKampalaController.dispose();
    _ttOverrideController.dispose();
    _exchangeRatePhase1Controller.dispose();
    _numberPlateController.dispose();
    _thirdPartyInsuranceController.dispose();
    _agentFeesController.dispose();
    _registrationProcessController.dispose();
    _registrationFeeController.dispose();
    _idfController.dispose();
    _infrastructureLevyController.dispose();
    _stampDutyController.dispose();
    _regFormController.dispose();
    _taxReasonController.dispose();
    _importDutyPctController.dispose();
    _envLevyPctController.dispose();
    _customColorController.dispose();
    _modelController.dispose();
    _modelSuffixController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onVehicleSelected(String make, String model, int year, int engineCC, double cifUSD) {
    setState(() {
      _selectedMake = make;
      _selectedModel = model;
      _modelController.text = model;
      _selectedYear = year;
      _selectedEngineCC = engineCC;
      _selectedCifUSD = cifUSD;
      _vehicleDescriptionController.text = '$make $model ($year) - $_selectedFuelType, $_selectedTransmission';
      _unitPriceController.text = cifUSD.toStringAsFixed(2);
    });
    _calculateTax();
    _updateTTField();
  }

  void _onVehicleSelectedWithSN(String make, String model, int year, int engineCC, double cifUSD, String? serialNumber) {
    setState(() {
      _selectedMake = make;
      _selectedModel = model;
      _modelController.text = model;
      _selectedYear = year;
      _selectedEngineCC = engineCC;
      _selectedCifUSD = cifUSD;
      _selectedSerialNumber = serialNumber;
      _vehicleDescriptionController.text = '$make $model ($year) - $_selectedFuelType, $_selectedTransmission${serialNumber != null ? ' [S/N: $serialNumber]' : ''}';
      _unitPriceController.text = cifUSD.toStringAsFixed(2);
    });
    _calculateTax();
    _updateTTField();
  }

  // S/N Verification section
  Widget _buildSNVerificationSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.verified_user, color: GlassLiquidTheme.accentBlue, size: 20),
              const SizedBox(width: 8),
              Text(
                'S/N Verification (Optional)',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w600,
                  color: GlassLiquidTheme.accentBlue,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Enter the S/N from your physical document to verify the CIF calculation',
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: GlassLiquidTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _snVerificationController,
                  decoration: InputDecoration(
                    hintText: 'Enter S/N (e.g., 1.0, 149, 688)',
                    hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
                    prefixIcon: Icon(Icons.tag, color: GlassLiquidTheme.textPrimary),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: Color(0xFFFFFAF0).withOpacity(0.3)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: Color(0xFFFFFAF0).withOpacity(0.3)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: Color(0xFFFFFAF0)),
                    ),
                  ),
                  style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _verifyWithSN,
                icon: _isVerifyingSN 
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.verified),
                label: Text(
                  'Verify',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: GlassLiquidTheme.accentBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ],
          ),
          if (_snVerificationResult != null) ...[
            const SizedBox(height: 12),
            _buildSNVerificationResult(),
          ],
        ],
      ),
    );
  }

  Future<void> _verifyWithSN() async {
    final serialNumber = _snVerificationController.text.trim();
    if (serialNumber.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a serial number to verify'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() {
      _isVerifyingSN = true;
      _snVerificationResult = null;
    });

    try {
      final result = await _enhancedService.validateVehicleData(
        make: _selectedMake ?? '',
        model: _selectedModel ?? '',
        year: _selectedYear ?? 2020,
        engineCC: _selectedEngineCC ?? 0,
        cifUSD: _selectedCifUSD ?? 0.0,
        serialNumber: serialNumber,
      );

      setState(() {
        _snVerificationResult = result;
        _isVerifyingSN = false;
      });

      if (result.isValid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ CIF verified with S/N $serialNumber'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );
      } else if (result.issues.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('⚠️ S/N $serialNumber suggests data corrections needed'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 3),
          ),
        );
      }

    } catch (e) {
      setState(() {
        _isVerifyingSN = false;
      });
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Verification error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildSNVerificationResult() {
    final result = _snVerificationResult!;
    
    Color statusColor;
    IconData statusIcon;
    
    if (result.isValid) {
      statusColor = Colors.green;
      statusIcon = Icons.check_circle;
    } else if (result.correctedVehicle != null) {
      statusColor = Colors.orange;
      statusIcon = Icons.warning;
    } else {
      statusColor = Colors.red;
      statusIcon = Icons.error;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: statusColor.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: statusColor.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(statusIcon, color: statusColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  result.isValid 
                      ? 'CIF verified with S/N ${result.serialNumber}'
                      : 'S/N ${result.serialNumber} suggests corrections',
                  style: GoogleFonts.poppins(
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          
          if (result.issues.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Suggested corrections:',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: GlassLiquidTheme.textPrimary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 4),
            ...result.issues.map((issue) => Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: Colors.orange, size: 14),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      issue,
                      style: GoogleFonts.poppins(
                        color: GlassLiquidTheme.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            )),
            
            if (result.correctedVehicle != null) ...[
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () => _applySNCorrections(result.correctedVehicle!),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                child: Text(
                  'Apply Corrections',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 12),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  void _applySNCorrections(UraVehicle correctedVehicle) {
    setState(() {
      _selectedMake = correctedVehicle.make;
      _selectedModel = correctedVehicle.model;
      _modelController.text = correctedVehicle.model;
      _selectedYear = correctedVehicle.year;
      _selectedEngineCC = correctedVehicle.engineCC;
      _selectedCifUSD = correctedVehicle.cifUsd;
      _selectedSerialNumber = correctedVehicle.serialNumber;
      _vehicleDescriptionController.text = '${correctedVehicle.make} ${correctedVehicle.model} (${correctedVehicle.year}) - $_selectedFuelType, $_selectedTransmission [S/N: ${correctedVehicle.serialNumber}]';
      _unitPriceController.text = correctedVehicle.cifUsd.toStringAsFixed(2);
    });
    _calculateTax();
    _updateTTField();
    
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✅ Vehicle data updated with S/N corrections'),
        backgroundColor: Colors.green,
      ),
    );
  }

  void _calculateTax() {
    if (_selectedMake == null || _selectedYear == null || _selectedCifUSD == null) {
      return;
    }

    setState(() {
      _isCalculatingTax = true;
    });

    try {
      final result = TaxCalculatorService.calculateVehicleTax(
        vehicleType: _selectedVehicleClass,
        year: _selectedYear!,
        cifUSD: _selectedCifUSD!,
        exchangeRate: double.tryParse(_exchangeRateController.text) ?? 3834.56,
        tonnage: _selectedVehicleClass == 'Car' ? null : _selectedTonnage,
      );

      setState(() {
        _taxResult = result;
        _isCalculatingTax = false;
      });
      
      // Update TT field with calculated value
      _updateTTField();
    } catch (e) {
      setState(() {
        _isCalculatingTax = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error calculating tax: $e')),
      );
    }
  }

  void _updateTTField() {
    final currentOverride = double.tryParse(_ttOverrideController.text) ?? 0.0;
    // Only update if no manual override is set - TT is fixed at 40
    if (currentOverride == 0.0) {
      _ttOverrideController.text = '40.00';
    }
  }

  String _determineVehicleType() {
    final description = _vehicleDescriptionController.text.toLowerCase();
    
    if (description.contains('truck') || description.contains('dumper') || 
        description.contains('tractor') || description.contains('trailer')) {
      return 'truck';
    } else if (description.contains('bus') || description.contains('minibus')) {
      return 'bus';
    } else if (description.contains('motorcycle') || description.contains('bike')) {
      return 'motorcycle';
    } else {
      return 'passenger_car';
    }
  }

  void _saveInvoice() async {
    if (widget.invoice?.isFinalized == true) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'This invoice is finalized and cannot be edited.',
              style: GoogleFonts.poppins(),
            ),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }
    if (!_formKey.currentState!.validate()) {
      return;
    }

    try {
      // Show loading indicator
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      // Update customer details if they were entered in the form
      Customer? updatedCustomer = widget.customer;
      if (_customerNameController.text.isNotEmpty) {
        if (widget.customer != null) {
          // Update existing customer (normalize email/phone to satisfy DB constraints)
          final rawName = _customerNameController.text.trim();
          String email = _customerEmailController.text.trim();
          String phone = _customerPhoneController.text.trim();
          final address = _customerAddressController.text.trim();

          if (phone.isEmpty) {
            phone = 'N/A';
          }

          final customerService = CustomerService();
          if (email.isEmpty) {
            final suffix = DateTime.now().millisecondsSinceEpoch;
            email = 'noemail+$suffix@customer.local';
          } else {
            final existing = await customerService.getCustomerByEmail(email);
            if (existing != null && existing.id != widget.customer!.id) {
              final suffix = DateTime.now().millisecondsSinceEpoch;
              email = email.replaceFirst('@', '+$suffix@');
            }
          }

          updatedCustomer = Customer(
            id: widget.customer!.id,
            name: rawName,
            email: email,
            phone: phone,
            address: address,
            company: widget.customer!.company,
            createdAt: widget.customer!.createdAt,
            updatedAt: DateTime.now(),
          );
          
          // Save updated customer details
          final customerProvider = Provider.of<CustomerProvider>(context, listen: false);
          final ok = await customerProvider.updateCustomer(updatedCustomer);
          if (!ok) {
            // Close loading dialog and report clear failure
            Navigator.of(context).pop();
            _showErrorDialog('Could not update customer. Please adjust email/phone and try again.');
            return;
          }
        } else {
          // Validate minimal customer data
          if (_customerNameController.text.trim().isEmpty) {
            Navigator.of(context).pop();
            _showErrorDialog('Please enter the customer name.');
            return;
          }
          // Create new customer (ensure DB constraints are met)
          final rawName = _customerNameController.text.trim();
          String email = _customerEmailController.text.trim();
          String phone = _customerPhoneController.text.trim();
          final address = _customerAddressController.text.trim();

          // Ensure phone is non-empty (DB requires NOT NULL)
          if (phone.isEmpty) {
            phone = 'N/A';
          }

          // Ensure email is non-empty and unique (DB has NOT NULL UNIQUE)
          final customerService = CustomerService();
          if (email.isEmpty) {
            final suffix = DateTime.now().millisecondsSinceEpoch;
            email = 'noemail+$suffix@customer.local';
          } else {
            final existing = await customerService.getCustomerByEmail(email);
            if (existing != null) {
              final suffix = DateTime.now().millisecondsSinceEpoch;
              email = email.replaceFirst('@', '+$suffix@');
            }
          }

          final newCustomer = Customer(
            id: null, // Let database auto-assign
            name: rawName,
            email: email,
            phone: phone,
            address: address,
            company: '',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );

          // Save new customer
          final customerProvider = Provider.of<CustomerProvider>(context, listen: false);
          final createdCustomer = await customerProvider.addCustomer(newCustomer);
          if (createdCustomer != null) {
            updatedCustomer = createdCustomer;
          } else {
            // Failed to save customer
            Navigator.of(context).pop();
            _showErrorDialog('Could not save customer. Please check name and email, then try again.');
            return;
          }
        }
      }

      // Ensure we have a persisted customer linked before saving invoice
      if (updatedCustomer == null || (updatedCustomer.id ?? 0) <= 0) {
        // Close loading dialog
        Navigator.of(context).pop();
        _showErrorDialog('Please enter customer details and ensure they are saved before saving the invoice.');
        return;
      }

      // Generate invoice number if creating new invoice
      String invoiceNumber = widget.invoice?.invoiceNumber ?? '';
      if (invoiceNumber.isEmpty) {
        final invoiceService = InvoiceService();
        invoiceNumber = await invoiceService.generateInvoiceNumber();
      }

      // Build from preview so saved data matches exactly what you saw
      final previewBase = _createPreviewInvoice()
          .copyWith(
            // Ensure real invoice number and correct customer linkage
            invoiceNumber: invoiceNumber,
            customerId: updatedCustomer.id ?? 0,
            customer: updatedCustomer,
            createdAt: widget.invoice?.createdAt ?? DateTime.now(),
            updatedAt: DateTime.now(),
          )
          // Recalculate totals from items for safety
          .calculateTotals();

      final invoice = previewBase;

      // Validate invoice before saving
      if (invoice.customerId <= 0) {
        Navigator.of(context).pop();
        _showErrorDialog('Invalid customer ID. Please ensure customer is saved.');
        return;
      }
      
      if (invoice.invoiceNumber.isEmpty) {
        Navigator.of(context).pop();
        _showErrorDialog('Invalid invoice number. Please try again.');
        return;
      }
      
      print('💾 Saving invoice:');
      print('   Invoice Number: ${invoice.invoiceNumber}');
      print('   Customer ID: ${invoice.customerId}');
      print('   Items count: ${invoice.items.length}');
      print('   Total Amount: ${invoice.totalAmount}');

    // Save invoice using InvoiceProvider
    final invoiceProvider = Provider.of<InvoiceProvider>(context, listen: false);
    
    // Check if this is an update or new invoice
    bool success;
    try {
      if (widget.invoice != null && widget.invoice!.id != null) {
        // Update existing invoice
        print('📝 Updating existing invoice ID: ${widget.invoice!.id}');
        final updatedInvoice = invoice.copyWith(id: widget.invoice!.id);
        success = await invoiceProvider.updateInvoice(updatedInvoice);
        print('✅ Update result: $success');
      } else {
        // Create new invoice
        print('➕ Creating new invoice');
        success = await invoiceProvider.addInvoice(invoice);
        print('✅ Create result: $success');
      }
    } catch (e) {
      print('❌ Error during save operation: $e');
      Navigator.of(context).pop();
      _showErrorDialog('Error saving invoice: ${e.toString()}');
      return;
    }
    
    // Close loading dialog
    Navigator.of(context).pop();
    
    if (success) {
      print('✅ Invoice saved successfully, refreshing providers...');
      // Refresh all providers to update dashboard
      try {
        await invoiceProvider.loadInvoices();
        Provider.of<CustomerProvider>(context, listen: false).loadCustomers();
        Provider.of<PaymentProvider>(context, listen: false).loadPayments();
        print('✅ Providers refreshed');
      } catch (e) {
        print('⚠️ Error refreshing providers: $e');
      }
      
      _showSuccessDialog(
        isUpdate: widget.invoice != null && widget.invoice!.id != null,
      );
    } else {
      print('❌ Invoice save returned false');
      _showErrorDialog('Failed to save invoice. Please check the console for details and try again.');
    }
    } catch (e) {
      // Close loading dialog if it's still open
      Navigator.of(context).pop();
      _showErrorDialog('Error saving invoice: ${e.toString()}');
    }
  }

  String _buildDetailedNotes(Customer? customer) {
    final buffer = StringBuffer();
    
    // Customer Details
    buffer.writeln('=== CUSTOMER DETAILS ===');
    buffer.writeln('Name: ${customer?.name ?? _customerNameController.text.trim()}');
    buffer.writeln('Email: ${customer?.email ?? _customerEmailController.text.trim()}');
    buffer.writeln('Phone: ${customer?.phone ?? _customerPhoneController.text.trim()}');
    buffer.writeln('Address: ${customer?.address ?? _customerAddressController.text.trim()}');
    buffer.writeln('');
    
    // Vehicle Details
    buffer.writeln('=== VEHICLE DETAILS ===');
    buffer.writeln('Description: ${_vehicleDescriptionController.text}');
    buffer.writeln('Make: ${_selectedMake ?? 'Unknown'}');
    buffer.writeln('Model: ${_selectedModel ?? 'Unknown'}');
    buffer.writeln('Year: ${_selectedYear ?? 2020}');
    buffer.writeln('Engine: ${_selectedEngineCC ?? 0} CC');
    buffer.writeln('Tonnage: ${_selectedTonnage ?? 0.0}');
    buffer.writeln('Quantity: ${_quantityController.text}');
    buffer.writeln('Serial Number: ${_snVerificationController.text}');
    buffer.writeln('');
    
    // Phase 1 Details
    buffer.writeln('=== PHASE 1 (UPFRONT COSTS) ===');
    buffer.writeln('C&F Mombasa: ${_tickCfMombasa ? _cfMombasaController.text : 'Not selected'}');
    buffer.writeln('C&F Kampala: ${_tickCfKampala ? _cfKampalaController.text : 'Not selected'}');
    buffer.writeln('Clearance Msa→Kla: ${_tickClearance ? _clearanceMsaToKlaController.text : 'Not selected'}');
    // Persist Phase 1 selections (can be 1 or 2 options)
    List<String> selectedOptions = [];
    if (_tickCfMombasa) selectedOptions.add('C&F Mombasa');
    if (_tickClearance) selectedOptions.add('Clearance');
    if (_tickCfKampala) selectedOptions.add('C&F Kampala');
    buffer.writeln('Phase 1 Selected Options: ${selectedOptions.join(', ') != '' ? selectedOptions.join(', ') : 'None'}');
    buffer.writeln('Phase 1 Rate: ${_exchangeRatePhase1Controller.text}');
    buffer.writeln('TT Charges: ${_ttOverrideController.text.isNotEmpty ? _ttOverrideController.text : '40'}');
    buffer.writeln('Phase 1 Total: ${_phaseOneTotal().toStringAsFixed(2)} UGX');
    buffer.writeln('');
    
    // Phase 2 Details
    buffer.writeln('Phase 2 Included: ${_includePhaseTwo ? 'Yes' : 'No'}');
    buffer.writeln('=== PHASE 2 (SETTLEMENT) ===');
    final rateTax = double.tryParse(_exchangeRateController.text) ?? 0.0;
    final uraUgx = _phaseTwoUraTaxesTotal();
    final plates = _includePhaseTwo ? (double.tryParse(_numberPlateController.text) ?? 714300.0) : 0.0;
    final insurance = _includePhaseTwo ? (double.tryParse(_thirdPartyInsuranceController.text) ?? 0.0) : 0.0;
    final agent = _includePhaseTwo ? (double.tryParse(_agentFeesController.text) ?? 400000.0) : 0.0;
    final registrationProcess = uraUgx + plates + insurance + agent;

    buffer.writeln('Duty Free: ${_dutyFree ? 'Yes' : 'No'}');
    buffer.writeln('Include tax to URA: ${_includeTaxToUra ? 'Yes' : 'No'}');
    if (_dutyFree) {
      buffer.writeln('Duty fees: UGX ${NumberFormat('#,##0.00').format(uraUgx)}');
    } else if (_includeTaxToUra) {
      buffer.writeln('URA Taxes: UGX ${NumberFormat('#,##0.00').format(uraUgx)} (USD ${NumberFormat('#,##0.00').format(rateTax == 0 ? 0 : uraUgx / rateTax)})');
    } else {
      buffer.writeln('URA Taxes: Not included');
    }
    if (_includePhaseTwo) {
      buffer.writeln('Number Plates: UGX ${NumberFormat('#,##0.00').format(plates)}');
      buffer.writeln('3rd Party Insurance: UGX ${NumberFormat('#,##0.00').format(insurance)}');
      buffer.writeln('Agency Fees: UGX ${NumberFormat('#,##0.00').format(agent)}');
    } else {
      buffer.writeln('Number Plates: Not selected');
      buffer.writeln('3rd Party Insurance: Not selected');
      buffer.writeln('Agency Fees: Not selected');
    }
    buffer.writeln('Registration Process: UGX ${NumberFormat('#,##0.00').format(registrationProcess)}');
    buffer.writeln('');
    
    // Tax Breakdown
    if (_taxResult != null) {
      final rateTax = double.tryParse(_exchangeRateController.text) ?? 0.0;
      final cv = (_selectedCifUSD ?? 0.0) * rateTax;
      final category = _vehicleTaxCategory();
      final isCar = category == 'car';
      final idf = isCar ? cv * 0.01 : 0.0;
      final importDutyPct = isCar
          ? 25.0
          : (double.tryParse(_importDutyPctController.text) ?? 25.0);
      final importDuty = cv * (importDutyPct / 100.0);
      final vat = (cv + importDuty) * 0.18;
      final wht = cv * 0.06;
      final infra = category == 'tractorHeadsAnd20Plus' ? 0.0 : cv * 0.015;
      final envPct = isCar
          ? 50.0
          : (double.tryParse(_envLevyPctController.text) ?? 20.0);
      final envLevy = isCar
          ? (_isEnvironmentalLevyApplicable() ? cv * (envPct / 100.0) : 0.0)
          : cv * (envPct / 100.0);
      // Tax breakdown is INDEPENDENT of Phase 2 - always save the actual calculated values
      // Phase 2 only affects whether Number Plates, Insurance, and Agent Fees are included

      buffer.writeln('=== TAX BREAKDOWN ===');
      buffer.writeln('Customs Value (CV): ${cv.toStringAsFixed(2)} UGX');
      buffer.writeln('Import Declaration (IDF): ${idf.toStringAsFixed(2)} UGX');
      buffer.writeln('Import Duty: ${importDuty.toStringAsFixed(2)} UGX');
      buffer.writeln('VAT (18%): ${vat.toStringAsFixed(2)} UGX');
      buffer.writeln('Withholding Tax: ${wht.toStringAsFixed(2)} UGX');
      buffer.writeln('Environmental Levy: ${envLevy.toStringAsFixed(2)} UGX');
      buffer.writeln('Infrastructure Levy: ${infra.toStringAsFixed(2)} UGX');
      buffer.writeln('Excise Duty: ${_taxResult!.exciseDuty.toStringAsFixed(2)} UGX');
      buffer.writeln('Vehicle Category: ${_taxResult!.vehicleCategory}');
      // Determine sheet used based on actual environmental levy: if > 0, "with surcharge", else "without surcharge"
      // Tax breakdown is now always calculated (independent of Phase 2), so just check envLevy
      final String sheetUsedValue = envLevy > 0 ? 'with surcharge' : 'without surcharge';
      buffer.writeln('Sheet Used: $sheetUsedValue');
      buffer.writeln('');
    }
    
    // Additional Notes
    if (_notesController.text.isNotEmpty) {
      buffer.writeln('=== ADDITIONAL NOTES ===');
      buffer.writeln(_notesController.text);
      buffer.writeln('');
    }
    
    return buffer.toString();
  }

  void _showSuccessDialog({required bool isUpdate}) {
    final isQuotation = widget.type == InvoiceType.quotation;
    final title = isUpdate
        ? (isQuotation ? 'Quotation Updated' : 'Invoice Updated')
        : (isQuotation ? 'Quotation Created' : 'Invoice Created');
    final body = isUpdate
        ? (isQuotation
            ? 'Your quotation has been updated successfully!'
            : 'Your invoice has been updated successfully!')
        : (isQuotation
            ? 'Your quotation has been created successfully!'
            : 'Your invoice has been created successfully!');
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          title,
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
        ),
        content: Text(
          body,
          style: GoogleFonts.poppins(),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).pop();
            },
            child: Text(
              'OK',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.accentBlue),
            ),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Error',
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.red),
        ),
        content: Text(
          message,
          style: GoogleFonts.poppins(),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            child: Text(
              'OK',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.accentBlue),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text(
              widget.type == InvoiceType.quotation ? 'Create Quotation' : 'Create Invoice',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.bold,
                color: GlassLiquidTheme.textPrimary,
              ),
            ),
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () => Navigator.of(context).pop(),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.save, color: Colors.white),
                onPressed: _saveInvoice,
              ),
            ],
          ),
          body: Container(
            decoration: BoxDecoration(
              gradient: themeProvider.backgroundGradient,
            ),
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildInvoiceHeaderTable(),
                    const SizedBox(height: 24),
                    _buildCustomerInformationTable(),
                    const SizedBox(height: 24),
                    _buildVehicleDetailsTable(),
                    const SizedBox(height: 24),
                    _buildPhaseOneUpfrontCostsTable(),
                    const SizedBox(height: 24),
                    _buildTaxBreakdownTable(),
                    const SizedBox(height: 24),
                    _buildPhaseTwoSettlementTable(),
                    const SizedBox(height: 24),
                    _buildQuickActionsCard(),
                    const SizedBox(height: 100), // Space for floating button
                  ],
                ),
              ),
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _saveInvoice,
            backgroundColor: Colors.white.withOpacity(0.14),
            icon: const Icon(Icons.save, color: Colors.white),
            label: Text(
              widget.type == InvoiceType.quotation ? 'Save Quotation' : 'Save Invoice',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.w600),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPhaseOneUpfrontCostsTable() {
    final cifUsd = _selectedCifUSD ?? 0.0;
    final ratePhase1 = double.tryParse(_exchangeRatePhase1Controller.text) ?? (double.tryParse(_exchangeRateController.text) ?? 0.0);
    
    // TT is fixed at 40 (no multiplication with CIF)
    final ttUsdFixed = 40.0;
    final ttUsdOverride = double.tryParse(_ttOverrideController.text) ?? 0.0;
    // Use override if provided, otherwise use fixed value of 40
    final ttUsd = ttUsdOverride > 0 ? ttUsdOverride : ttUsdFixed;
    final ttUgx = ttUsd * ratePhase1;

    // C&F calculation logic:
    // Use controller values when ticked, otherwise 0.0
    final cfMsaUsd = _tickCfMombasa ? (double.tryParse(_cfMombasaController.text) ?? 0.0) : 0.0;
    final cfKlaUsd = _tickCfKampala ? (double.tryParse(_cfKampalaController.text) ?? 0.0) : 0.0;
    final clearanceUsd = _tickClearance ? (double.tryParse(_clearanceMsaToKlaController.text) ?? 0.0) : 0.0;
    
    // Convert USD to UGX using Phase 1 exchange rate
    final cfMsaValue = cfMsaUsd * ratePhase1;
    final cfKlaValue = cfKlaUsd * ratePhase1;
    final clearanceValue = clearanceUsd * ratePhase1;
    
    // Use _phaseOneTotal() to correctly sum all selected options (can be 1 or 2)
    final firstInstallment = _phaseOneTotal();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.payments, color: Colors.white),
                const SizedBox(width: 12),
                Text(
                  'Phase 1 - Upfront Costs',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
                const Spacer(),
                if (_selectedMake != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.green.withOpacity(0.4)),
                    ),
                    child: Text(
                      '${_selectedMake} ${_selectedModel ?? ''} (${_selectedYear ?? ''})',
                      style: GoogleFonts.poppins(color: Colors.green, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Selection: C&F path (only one active at a time)
                Table(
                  columnWidths: const {
                    0: FlexColumnWidth(1),
                    1: FlexColumnWidth(1),
                    2: FlexColumnWidth(1),
                  },
                  children: [
                    TableRow(
                      children: [
                        _buildTableHeader('C&F Mombasa'),
                        _buildTableHeader('Clearance Msa→Kla'),
                        _buildTableHeader('C&F Kampala'),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(
                          CheckboxListTile(
                            value: _tickCfMombasa,
                            onChanged: (v) {
                              setState(() {
                                final newValue = v ?? false;
                                // Count current selections
                                int currentSelections = 0;
                                if (_tickCfMombasa) currentSelections++;
                                if (_tickClearance) currentSelections++;
                                if (_tickCfKampala) currentSelections++;
                                
                                // If trying to select and already have 2 selected, prevent
                                if (newValue && !_tickCfMombasa && currentSelections >= 2) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('You can select maximum 2 options'),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                  return;
                                }
                                
                                _tickCfMombasa = newValue;
                                if (_tickCfMombasa) {
                                  // Set default value to 0 when ticked
                                  if (_cfMombasaController.text.trim().isEmpty) {
                                    _cfMombasaController.text = '0';
                                  }
                                } else {
                                  // Reset to 0 when unticked
                                  _cfMombasaController.text = '0';
                                }
                                _applyPhaseTwoDefaultFromSelections();
                              });
                            },
                            title: Text('C&F Mombasa', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontSize: 12)),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                          ),
                        ),
                        _buildTableCell(
                          CheckboxListTile(
                            value: _tickClearance,
                            onChanged: (v) {
                              setState(() {
                                final newValue = v ?? false;
                                // Count current selections
                                int currentSelections = 0;
                                if (_tickCfMombasa) currentSelections++;
                                if (_tickClearance) currentSelections++;
                                if (_tickCfKampala) currentSelections++;
                                
                                // If trying to select and already have 2 selected, prevent
                                if (newValue && !_tickClearance && currentSelections >= 2) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('You can select maximum 2 options'),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                  return;
                                }
                                
                                _tickClearance = newValue;
                                if (_tickClearance) {
                                  // Set default value to 0 when ticked
                                  if (_clearanceMsaToKlaController.text.trim().isEmpty) {
                                    _clearanceMsaToKlaController.text = '0';
                                  }
                                } else {
                                  // Reset to 0 when unticked
                                  _clearanceMsaToKlaController.text = '0';
                                }
                                _applyPhaseTwoDefaultFromSelections();
                              });
                            },
                            title: Text('Clearance', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontSize: 12)),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                          ),
                        ),
                        _buildTableCell(
                          CheckboxListTile(
                            value: _tickCfKampala,
                            onChanged: (v) {
                              setState(() {
                                final newValue = v ?? false;
                                // Count current selections
                                int currentSelections = 0;
                                if (_tickCfMombasa) currentSelections++;
                                if (_tickClearance) currentSelections++;
                                if (_tickCfKampala) currentSelections++;
                                
                                // If trying to select and already have 2 selected, prevent
                                if (newValue && !_tickCfKampala && currentSelections >= 2) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('You can select maximum 2 options'),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                  return;
                                }
                                
                                _tickCfKampala = newValue;
                                if (_tickCfKampala) {
                                  // Set default value to 0 when ticked
                                  if (_cfKampalaController.text.trim().isEmpty) {
                                    _cfKampalaController.text = '0';
                                  }
                                } else {
                                  // Reset to 0 when unticked
                                  _cfKampalaController.text = '0';
                                }
                                _applyPhaseTwoDefaultFromSelections();
                              });
                            },
                            title: Text('C&F Kampala', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontSize: 12)),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: CheckboxListTile(
                        value: _includePhaseTwo,
                        onChanged: (v) {
                          setState(() {
                            _setPhaseTwoInclusion(v ?? false);
                          });
                        },
                        title: Text(
                          'Phase 2',
                          style: GoogleFonts.poppins(
                            color: GlassLiquidTheme.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Include settlement in calculation and PDF',
                          style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 12),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: CheckboxListTile(
                        value: _dutyFree,
                        onChanged: (v) {
                          setState(() {
                            _dutyFree = v ?? false;
                            if (_dutyFree) _includeTaxToUra = false;
                          });
                        },
                        title: Text(
                          'Duty free',
                          style: GoogleFonts.poppins(
                            color: GlassLiquidTheme.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Only registration fee, stamp duty and reg form',
                          style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 12),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: CheckboxListTile(
                        value: _includeTaxToUra,
                        onChanged: _dutyFree
                            ? null
                            : (v) {
                                setState(() {
                                  _includeTaxToUra = v ?? true;
                                  if (_includeTaxToUra) _dutyFree = false;
                                });
                              },
                        title: Text(
                          'Include tax to URA',
                          style: GoogleFonts.poppins(
                            color: GlassLiquidTheme.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Include URA taxes in invoice (untick to exclude)',
                          style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 12),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Cost breakdown table
                Table(
                  columnWidths: const {
                    0: FlexColumnWidth(2),
                    1: FlexColumnWidth(1),
                    2: FlexColumnWidth(1),
                  },
                  children: [
                    TableRow(
                      children: [
                        _buildTableHeader('Description'),
                        _buildTableHeader('USD'),
                        _buildTableHeader('UGX'),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('C&F Mombasa (Japan → Mombasa)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCell(
                          TextFormField(
                            controller: _cfMombasaController,
                            enabled: _tickCfMombasa,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            onChanged: (value) {
                              if (_tickCfMombasa) {
                                setState(() {
                                  // Trigger rebuild to update UGX display
                                });
                              }
                            },
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              disabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            ),
                          ),
                        ),
                        _buildTableCell(Text('${NumberFormat('#,##0.00').format(cfMsaValue)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('Clearance Mombasa → Kampala', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCell(
                          TextFormField(
                            controller: _clearanceMsaToKlaController,
                            enabled: _tickClearance,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            onChanged: (value) {
                              if (_tickClearance) {
                                setState(() {
                                  // Trigger rebuild to update UGX display
                                });
                              }
                            },
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              disabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            ),
                          ),
                        ),
                        _buildTableCell(Text('${NumberFormat('#,##0.00').format(clearanceValue)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('C&F Kampala (Japan → Kampala)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCell(
                          TextFormField(
                            controller: _cfKampalaController,
                            enabled: _tickCfKampala,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            onChanged: (value) {
                              if (_tickCfKampala) {
                                setState(() {
                                  // Trigger rebuild to update UGX display
                                });
                              }
                            },
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              disabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            ),
                          ),
                        ),
                        _buildTableCell(Text('${NumberFormat('#,##0.00').format(cfKlaValue)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('TT Charges', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCell(
                          TextFormField(
                            controller: _ttOverrideController,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            onChanged: (value) {
                              setState(() {
                                // Trigger rebuild to update total
                              });
                            },
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            ),
                          ),
                        ),
                        _buildTableCell(Text('${NumberFormat('#,##0.00').format(ttUsd * ratePhase1)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Exchange Rate (UGX/USD)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary)),
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _isExchangeRatePhase1Locked 
                                      ? Colors.orange.withOpacity(0.2) 
                                      : Colors.green.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: _isExchangeRatePhase1Locked ? Colors.orange : Colors.green,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _isExchangeRatePhase1Locked ? Icons.lock : Icons.lock_open,
                                      size: 12,
                                      color: _isExchangeRatePhase1Locked ? Colors.orange : Colors.green,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _isExchangeRatePhase1Locked ? 'Locked' : 'Unlocked',
                                      style: GoogleFonts.poppins(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w500,
                                        color: _isExchangeRatePhase1Locked ? Colors.orange : Colors.green,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        _buildTableCell(Text('1.00', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        _buildTableCell(
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _exchangeRatePhase1Controller,
                                  enabled: !_isExchangeRatePhase1Locked,
                                  style: GoogleFonts.poppins(
                                    color: _isExchangeRatePhase1Locked 
                                        ? GlassLiquidTheme.textTertiary 
                                        : GlassLiquidTheme.textPrimary,
                                  ),
                                  keyboardType: TextInputType.number,
                                  onChanged: (value) {
                                    setState(() {
                                      // Trigger rebuild to update all UGX displays
                                    });
                                  },
                                  decoration: InputDecoration(
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                    ),
                                    disabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(color: Colors.white.withOpacity(0.2)),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                icon: Icon(
                                  _isExchangeRatePhase1Locked ? Icons.lock : Icons.lock_open,
                                  color: _isExchangeRatePhase1Locked ? Colors.orange : Colors.green,
                                  size: 20,
                                ),
                                tooltip: _isExchangeRatePhase1Locked ? 'Unlock to edit' : 'Lock to prevent changes',
                                onPressed: _toggleExchangeRatePhase1Lock,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Total
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: GlassLiquidTheme.accentBlue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: GlassLiquidTheme.accentBlue.withOpacity(0.3)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('First Installment Total', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
                      Text(
                        'UGX ${NumberFormat('#,##0.00').format(firstInstallment)}',
                        style: GoogleFonts.poppins(color: GlassLiquidTheme.accentBlue, fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhaseTwoSettlementTable() {
    // Get values from controllers
    final rawPlates = double.tryParse(_numberPlateController.text) ?? 714300.0;
    final rawInsurance = double.tryParse(_thirdPartyInsuranceController.text) ?? 0.0;
    final rawAgent = double.tryParse(_agentFeesController.text) ?? 400000.0;
    final plates = _includePhaseTwo ? rawPlates : 0.0;
    final insurance = _includePhaseTwo ? rawInsurance : 0.0;
    final agent = _includePhaseTwo ? rawAgent : 0.0;
    
    // Calculate taxes payable to URA using the tax breakdown rate

    final rateTax = double.tryParse(_exchangeRateController.text) ?? 0.0; // Tax breakdown rate
    final ratePhase1 = double.tryParse(_exchangeRatePhase1Controller.text) ?? rateTax; // Phase 1 conversion rate

    // Taxes payable to URA should equal Total (Taxes + Fees) from the tax card
    // Recompute here to ensure Phase 2 displays the same figure
    final cv = (_selectedCifUSD ?? 0.0) * rateTax;
    final category = _vehicleTaxCategory();
    final isCar = category == 'car';
    // Import Declaration Fees: car sheets only (see _phaseTwoUraTaxesTotal).
    final idf = isCar ? cv * 0.01 : 0.0;
    // Import Duty: 25% for Car; otherwise customizable via controller
    final importDutyPct = isCar
        ? 25.0
        : (double.tryParse(_importDutyPctController.text) ?? 25.0);
    final importDuty = cv * (importDutyPct / 100.0);
    final vat = (cv + importDuty) * 0.18;
    final wht = cv * 0.06;
    // Infrastructure Levy: 0% for Tractor Heads and 20>, 1.5% otherwise.
    final infra = category == 'tractorHeadsAnd20Plus' ? 0.0 : cv * 0.015;
    // Environmental Levy (aka Surcharge): year-gated for Car only; flat rate for trucks.
    final isEnvYearApplicable = _isEnvironmentalLevyApplicable();
    final envPct = isCar
        ? 50.0
        : (double.tryParse(_envLevyPctController.text) ?? 20.0);
    final envLevy = isCar
        ? (isEnvYearApplicable ? cv * (envPct / 100.0) : 0.0)
        : cv * (envPct / 100.0);
    final defaultRegFee =
        (category == 'sevenTonne' || category == 'tractorHeadsAnd20Plus')
            ? 1250000.0
            : 1500000.0;
    final regFee = double.tryParse(_registrationFeeController.text) ?? defaultRegFee;
    final stamp = double.tryParse(_stampDutyController.text) ?? 18000.0;
    final regForm = double.tryParse(_regFormController.text) ?? 35000.0;
    final uraTaxes = _includePhaseTwo ? (importDuty + vat + wht + envLevy + idf + infra + regFee + stamp + regForm) : 0.0;

    // Registration Process = URA Taxes + Number Plate + 3rd Party Insurance + Agent Fees
    final regProcess = uraTaxes + plates + insurance + agent;

    // Second installment equals Registration Process
    final secondInstallment = regProcess;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.assignment_turned_in, color: Colors.white),
                const SizedBox(width: 12),
                Text(
                  'Phase 2 - Settlement',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Settlement breakdown table
                Table(
                  columnWidths: const {
                    0: FlexColumnWidth(3),
                    1: FlexColumnWidth(2),
                  },
                  children: [
                    TableRow(
                      children: [
                        _buildTableHeader('Settlement Component'),
                        _buildTableCellRight(Text('UGX', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: GlassLiquidTheme.textPrimary))),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('Taxes payable to URA', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCellRight(Text('${NumberFormat('#,##0').format(uraTaxes)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('Number Plate', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCellRight(
                          TextFormField(
                            controller: _numberPlateController,
                            enabled: _includePhaseTwo,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.orange),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            onChanged: (value) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('3rd Party Insurance', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCellRight(
                          TextFormField(
                            controller: _thirdPartyInsuranceController,
                            enabled: _includePhaseTwo,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.orange),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            onChanged: (value) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('Agent Fees (Registration Process)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCellRight(
                          TextFormField(
                            controller: _agentFeesController,
                            enabled: _includePhaseTwo,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.orange),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            onChanged: (value) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableCell(Text('Registration Process', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                        _buildTableCellRight(Text('${NumberFormat('#,##0').format(regProcess)}', style: GoogleFonts.poppins(color: Colors.orange, fontWeight: FontWeight.bold))),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Totals
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.purple.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.purple.withOpacity(0.3)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Registration Process (Total)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
                          Text(
                            'UGX ${NumberFormat('#,##0').format(secondInstallment)}',
                            style: GoogleFonts.poppins(color: Colors.purple, fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Grand Total (Phase 1 + Phase 2)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 18)),
                          Text(
                            'UGX ${NumberFormat('#,##0').format(secondInstallment + _phaseOneTotal())}',
                            style: GoogleFonts.poppins(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 18),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------- Technical Pane ----------
  Widget _buildTechnicalPane() {
    final cif = _selectedCifUSD ?? 0.0;
    final rate = double.tryParse(_exchangeRateController.text) ?? 0.0;
    final cv = cif * rate;
    final idf = double.tryParse(_idfController.text) ?? 0.0;
    final infra = double.tryParse(_infrastructureLevyController.text) ?? 0.0;
    final stamp = double.tryParse(_stampDutyController.text) ?? 0.0;
    final regForm = double.tryParse(_regFormController.text) ?? 0.0;

    return GlassContainer(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, color: Color(0xFF667EEA)),
              const SizedBox(width: 12),
              Text('Technical Breakdown', style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.bold, color: GlassLiquidTheme.textPrimary)),
            ],
          ),
          const SizedBox(height: 12),
          _buildReadOnlyRow('CIF (USD)', cif, currency: ''),
          _buildReadOnlyRow('Rate (UGX/USD)', rate, currency: ''),
          _buildReadOnlyRow('Year', (_selectedYear ?? 0).toDouble(), currency: ''),
          _buildReadOnlyRow('Customs Value (CV)', cv),
          const Divider(color: Colors.white24),
          _buildAmountField('Import Declaration Fees (IDF)', _idfController),
          _buildAmountField('Stamp Duty', _stampDutyController),
          _buildAmountField('Reg Form', _regFormController),
          _buildAmountField('Infrastructure Levy', _infrastructureLevyController),
        ],
      ),
      ),
    );
  }

  // ---------- Helpers ----------
  double _phaseOneTotal() {
    // Sum all selected Phase 1 options (can be 1 or 2 selections)
    // TT charges are always included (independent)
    final ratePhase1 = double.tryParse(_exchangeRatePhase1Controller.text) ?? (double.tryParse(_exchangeRateController.text) ?? 0.0);
    final ttUsdFixed = 40.0;
    final ttUsdOverride = double.tryParse(_ttOverrideController.text) ?? 0.0;
    final ttUsd = ttUsdOverride > 0 ? ttUsdOverride : ttUsdFixed;
    final ttUgx = ttUsd * ratePhase1;

    double total = 0.0;
    
    // Add C&F Mombasa if selected
    if (_tickCfMombasa) {
      final cfMsaUsd = double.tryParse(_cfMombasaController.text) ?? 0.0;
      total += cfMsaUsd * ratePhase1;
    }
    
    // Add Clearance Mombasa→Kampala if selected
    if (_tickClearance) {
      final clearanceUsd = double.tryParse(_clearanceMsaToKlaController.text) ?? 0.0;
      total += clearanceUsd * ratePhase1;
    }
    
    // Add C&F Kampala if selected
    if (_tickCfKampala) {
      final cfKlaUsd = double.tryParse(_cfKampalaController.text) ?? 0.0;
      total += cfKlaUsd * ratePhase1;
    }

    // Always add TT charges
    return total + ttUgx;
  }

  double _dutyFreeFeesTotal() {
    final category = _vehicleTaxCategory();
    final defaultRegFee =
        (category == 'sevenTonne' || category == 'tractorHeadsAnd20Plus')
            ? 1250000.0
            : 1500000.0;
    final regFee = double.tryParse(_registrationFeeController.text) ?? defaultRegFee;
    final stamp = double.tryParse(_stampDutyController.text) ?? 18000.0;
    final regForm = double.tryParse(_regFormController.text) ?? 35000.0;
    return regFee + stamp + regForm;
  }

  double _phaseTwoUraTaxesTotal() {
    if (_dutyFree) return _dutyFreeFeesTotal();
    // When "Include tax to URA" is unticked, do not include URA taxes (default is ticked).
    if (!_includeTaxToUra) return 0.0;
    // Taxes to URA is INDEPENDENT of Phase 2 - calculate when included
    final cv = (_selectedCifUSD ?? 0.0) * (double.tryParse(_exchangeRateController.text) ?? 0.0);
    if (cv == 0.0) return 0.0;
    
    final category = _vehicleTaxCategory();
    final isCar = category == 'car';

    // Import Declaration Fees: only on the two car sheets in the source
    // workbook ("with surcharge" / "without Surcharge") -- the truck
    // sheets (Trucks & Cabins / 7 Tonne Trucks / Tractor Heads and 20>)
    // start straight at Import Duty with no separate IDF line.
    final idf = isCar ? cv * 0.01 : 0.0;
    final importDutyPct2 = isCar
        ? 25.0
        : (double.tryParse(_importDutyPctController.text) ?? 25.0);
    final importDuty = cv * (importDutyPct2 / 100.0);
    final vat = (cv + importDuty) * 0.18;
    // Align with the in-app Invoice Details screen: WHT is computed on CV (CIF UGX) only.
    final wht = cv * 0.06;
    // Infrastructure Levy: 1.5% on every sheet except Tractor Heads and
    // 20>, where the source workbook has it at 0%.
    final infra = category == 'tractorHeadsAnd20Plus' ? 0.0 : cv * 0.015;
    // Environmental/surcharge levy: for cars this is year-gated (the
    // source workbook's "with surcharge" vs "without Surcharge" sheets);
    // for every truck category it's a flat rate, not year-gated (the
    // workbook's truck sheets apply it unconditionally).
    final isEnvYearApplicable2 = _isEnvironmentalLevyApplicable();
    final envPct2 = isCar
        ? 50.0
        : (double.tryParse(_envLevyPctController.text) ?? 20.0);
    final envLevy = isCar
        ? (isEnvYearApplicable2 ? cv * (envPct2 / 100.0) : 0.0)
        : cv * (envPct2 / 100.0);
    // Registration fee: 1,500,000 for Car / Trucks & Cabins, 1,250,000 for
    // 7 Tonne Trucks / Tractor Heads and 20> (per the source workbook) --
    // the field is editable, this is only the fallback if it's untouched.
    final defaultRegFee =
        (category == 'sevenTonne' || category == 'tractorHeadsAnd20Plus')
            ? 1250000.0
            : 1500000.0;
    final regFee = double.tryParse(_registrationFeeController.text) ?? defaultRegFee;
    final stamp = double.tryParse(_stampDutyController.text) ?? 18000.0;
    final regForm = double.tryParse(_regFormController.text) ?? 35000.0;
    return importDuty + vat + wht + envLevy + idf + infra + regFee + stamp + regForm;
  }

  Widget _buildAmountField(String label, TextEditingController controller, {String? hint}) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
        hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
          borderSide: BorderSide(color: Color(0xFFFFFAF0)),
        ),
        filled: true,
        fillColor: Colors.white.withOpacity(0.05),
        prefixIcon: Icon(Icons.attach_money, color: GlassLiquidTheme.textPrimary, size: 18),
      ),
      style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
    );
  }

  Widget _buildReadOnlyRow(String label, double amount, {String currency = 'UGX'}) {
    final NumberFormat moneyFmt = NumberFormat('#,##0.00');
    final NumberFormat intFmt = NumberFormat('#,##0');
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary)),
        Text(
          () {
            if (label.toLowerCase().contains('year')) {
              return intFmt.format(amount);
            }
            final formatted = moneyFmt.format(amount);
            return currency.isEmpty ? formatted : '$currency $formatted';
          }(),
          style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

// class continues...

  Widget _buildInvoiceHeaderTable() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.receipt_long, color: Colors.white),
                const SizedBox(width: 12),
                Text(
                  'Invoice Information',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Table(
              columnWidths: const {
                0: FlexColumnWidth(1),
                1: FlexColumnWidth(2),
                2: FlexColumnWidth(1),
                3: FlexColumnWidth(2),
              },
              children: [
                TableRow(
                  children: [
                    _buildTableHeader('Invoice Number'),
                    _buildTableCell(
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white.withOpacity(0.3)),
                            borderRadius: BorderRadius.circular(8),
                          color: Colors.white.withOpacity(0.1),
                        ),
                        child: Text(
                          widget.invoice?.invoiceNumber ?? 'Auto-generated',
                          style: GoogleFonts.poppins(
                            color: GlassLiquidTheme.textSecondary,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                    _buildTableHeader('Invoice Date'),
                    _buildTableCell(
                      TextFormField(
                        controller: _invoiceDateController,
                        style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Auto-set from current date',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        readOnly: true,
                        enableInteractiveSelection: false,
                      ),
                    ),
                  ],
                ),
                TableRow(
                  children: [
                    _buildTableHeader('Due Date'),
                    _buildTableCell(
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _dueDateController,
                              style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                              decoration: InputDecoration(
                                hintText: 'YYYY-MM-DD (default: +5 working days)',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              ),
                              onTap: () => _selectDueDate(),
                              readOnly: true, // Use date picker instead of manual input
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: _selectDueDate,
                            icon: const Icon(Icons.calendar_today, color: Colors.orange),
                            tooltip: 'Select due date',
                          ),
                        ],
                      ),
                    ),
                    _buildTableHeader('Status'),
                    _buildTableCell(_buildInvoiceStatusBadge()),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Invoice status chip on the form (draft / sent / …, or Final when PDF-locked).
  Widget _buildInvoiceStatusBadge() {
    final fin = widget.invoice?.isFinalized == true;
    final st = widget.invoice?.status ?? InvoiceStatus.draft;
    String label;
    Color fg;
    Color bg;
    if (fin) {
      label = 'Final';
      fg = Colors.tealAccent;
      bg = Colors.teal;
    } else {
      label = st.name;
      if (label.isNotEmpty) {
        label = label[0].toUpperCase() + label.substring(1);
      }
      fg = Colors.orange;
      bg = Colors.orange;
      if (st == InvoiceStatus.sent) {
        fg = Colors.white;
        bg = GlassLiquidTheme.accentBlue;
      } else if (st == InvoiceStatus.paid) {
        fg = Colors.lightGreenAccent;
        bg = Colors.green;
      }
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg.withOpacity(0.2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: bg.withOpacity(0.5)),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildCustomerInformationTable() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.person, color: Colors.white),
                const SizedBox(width: 12),
                Text(
                  'Customer Information',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Table(
              columnWidths: const {
                0: FlexColumnWidth(1),
                1: FlexColumnWidth(2),
                2: FlexColumnWidth(1),
                3: FlexColumnWidth(2),
              },
              children: [
                TableRow(
                  children: [
                    _buildTableHeader('Customer Name'),
                    _buildTableCell(
                      TextFormField(
                        controller: _customerNameController,
                        style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Please enter customer name';
                          }
                          return null;
                        },
                        decoration: InputDecoration(
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                    ),
                    _buildTableHeader('Email'),
                    _buildTableCell(
                      TextFormField(
                        controller: _customerEmailController,
                        style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          hintText: 'N/A',
                          hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                    ),
                  ],
                ),
                TableRow(
                  children: [
                    _buildTableHeader('Phone'),
                    _buildTableCell(
                      TextFormField(
                        controller: _customerPhoneController,
                        style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                    ),
                    _buildTableHeader('Address'),
                    _buildTableCell(
                      TextFormField(
                        controller: _customerAddressController,
                        style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: 'N/A',
                          hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableHeader(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Text(
        text,
        style: GoogleFonts.poppins(
          fontWeight: FontWeight.w600,
          color: GlassLiquidTheme.textSecondary,
          fontSize: 14,
        ),
      ),
    );
  }

  Widget _buildTableCell(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: child,
    );
  }

  Widget _buildTableCellRight(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: Align(
        alignment: Alignment.centerRight,
        child: child,
      ),
    );
  }

  Widget _buildVehicleDetailsTable() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.directions_car, color: Colors.white),
                const SizedBox(width: 12),
                Text(
                  'Vehicle Details',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // URA Vehicle Lookup Section
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A0E21),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white.withOpacity(0.1)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Search URA Database',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600,
                              color: GlassLiquidTheme.textPrimary,
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: () async {
                              final selectedVehicle = await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const PdfManagementScreen(),
                                ),
                              );
                              if (selectedVehicle != null && selectedVehicle is UraVehicle) {
                                _onVehicleSelectedWithSN(
                                  selectedVehicle.make,
                                  selectedVehicle.model,
                                  selectedVehicle.year,
                                  selectedVehicle.engineCC,
                                  selectedVehicle.cifUsd,
                                  selectedVehicle.serialNumber,
                                );
                              }
                            },
                            icon: const Icon(Icons.picture_as_pdf, size: 16),
                            label: Text(
                              'PDF Search',
                              style: GoogleFonts.poppins(fontSize: 12),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: GlassLiquidTheme.accentBlue,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Select vehicle from the official URA database to auto-populate details and calculate accurate taxes.',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: GlassLiquidTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      UraLookupWidget(
                        onVehicleSelected: _onVehicleSelectedWithSN,
                        initialMake: _selectedMake,
                        initialModel: _selectedModel,
                        initialYear: _selectedYear,
                        initialEngineCC: _selectedEngineCC,
                        initialCifUSD: _selectedCifUSD,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Vehicle Details Table
                Table(
                  columnWidths: const {
                    0: FlexColumnWidth(1),
                    1: FlexColumnWidth(2),
                    2: FlexColumnWidth(1),
                    3: FlexColumnWidth(2),
                  },
                  children: [
                    TableRow(
                      children: [
                        _buildTableHeader('Make'),
                        _buildTableCell(
                          TextFormField(
                            controller: TextEditingController(text: _selectedMake ?? ''),
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                        ),
                        _buildTableHeader('Model'),
                        _buildTableCell(
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: _modelController,
                                  style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                  decoration: InputDecoration(
                                    hintText: 'e.g. 120i',
                                    hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary, fontSize: 12),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Text(' / ', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary)),
                              ),
                              Expanded(
                                child: TextFormField(
                                  controller: _modelSuffixController,
                                  style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                  decoration: InputDecoration(
                                    hintText: 'Optional',
                                    hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary, fontSize: 12),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableHeader('Year'),
                        _buildTableCell(
                          TextFormField(
                            controller: TextEditingController(text: _selectedYear?.toString() ?? ''),
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                        ),
                        _buildTableHeader('Engine CC'),
                        _buildTableCell(
                          TextFormField(
                            controller: TextEditingController(text: _selectedEngineCC?.toString() ?? ''),
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableHeader('CIF USD'),
                        _buildTableCell(
                          TextFormField(
                            controller: TextEditingController(text: _selectedCifUSD?.toString() ?? ''),
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                        ),
                        _buildTableHeader('Serial Number'),
                        _buildTableCell(
                          TextFormField(
                            controller: _snVerificationController,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableHeader('Chassis No.'),
                        _buildTableCell(
                          TextFormField(
                            controller: _chassisNoController,
                            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                            decoration: InputDecoration(
                              hintText: 'Enter chassis/VIN',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                        ),
                        _buildTableHeader(''),
                        const SizedBox.shrink(),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableHeader('Fuel Type'),
                        _buildTableCell(
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.white.withOpacity(0.3)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedFuelType,
                                isExpanded: true,
                                dropdownColor: Colors.grey[800],
                                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                items: _fuelTypeOptions.map((String fuelType) {
                                  return DropdownMenuItem<String>(
                                    value: fuelType,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      child: Text(fuelType),
                                    ),
                                  );
                                }).toList(),
                                onChanged: (String? newValue) {
                                  if (newValue != null) {
                                    setState(() {
                                      _selectedFuelType = newValue;
                                    });
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                        _buildTableHeader('Transmission'),
                        _buildTableCell(
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.white.withOpacity(0.3)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedTransmission,
                                isExpanded: true,
                                dropdownColor: Colors.grey[800],
                                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                items: _transmissionOptions.map((String transmission) {
                                  return DropdownMenuItem<String>(
                                    value: transmission,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      child: Text(transmission),
                                    ),
                                  );
                                }).toList(),
                                onChanged: (String? newValue) {
                                  if (newValue != null) {
                                    setState(() {
                                      _selectedTransmission = newValue;
                                    });
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        _buildTableHeader('Vehicle Type'),
                        _buildTableCell(
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.white.withOpacity(0.3)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedVehicleClass,
                                isExpanded: true,
                                dropdownColor: Colors.grey[800],
                                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                items: _vehicleTypeOptions.map((String vt) {
                                  return DropdownMenuItem<String>(
                                    value: vt,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      child: Text(vt),
                                    ),
                                  );
                                }).toList(),
                                onChanged: (String? newValue) {
                                  if (newValue != null) {
                                    setState(() {
                                      _selectedVehicleClass = newValue;
                                      // When switching class, reset duty/levy/reg-fee defaults to match it.
                                      _applyVehicleTaxCategoryDefaults();
                                    });
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                        _buildTableHeader(''),
                        const SizedBox.shrink(),
                      ],
                    ),
                    if (_selectedVehicleClass != 'Car')
                      TableRow(
                        children: [
                          _buildTableHeader('Custom Tax %'),
                          _buildTableCell(
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _importDutyPctController,
                                    keyboardType: TextInputType.number,
                                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                    decoration: InputDecoration(
                                      hintText: 'Import Duty %',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                      ),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: _envLevyPctController,
                                    keyboardType: TextInputType.number,
                                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                    decoration: InputDecoration(
                                      hintText: 'Environmental (Surcharge) %',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                      ),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _buildTableHeader(''),
                          const SizedBox.shrink(),
                        ],
                      ),
                    TableRow(
                      children: [
                        _buildTableHeader('Color'),
                        _buildTableCell(
                          Row(
                            children: [
                              Expanded(
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.white.withOpacity(0.3)),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<String>(
                                      value: _isCustomColor ? 'Custom...' : _selectedColor,
                                      isExpanded: true,
                                      dropdownColor: Colors.grey[800],
                                      style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                      items: [
                                        ..._colorOptions.map((c) => DropdownMenuItem<String>(
                                              value: c,
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                child: Text(c),
                                              ),
                                            )),
                                        const DropdownMenuItem<String>(
                                          value: 'Custom...',
                                          child: Padding(
                                            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                            child: Text('Custom...'),
                                          ),
                                        ),
                                      ],
                                      onChanged: (String? newValue) {
                                        if (newValue == null) return;
                                        setState(() {
                                          if (newValue == 'Custom...') {
                                            _isCustomColor = true;
                                            if (_customColorController.text.isEmpty) {
                                              _customColorController.text = _selectedColor;
                                            }
                                          } else {
                                            _isCustomColor = false;
                                            _selectedColor = newValue;
                                          }
                                        });
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              if (_isCustomColor) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: _customColorController,
                                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                    decoration: InputDecoration(
                                      hintText: 'Enter custom color',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                      ),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    ),
                                    onChanged: (v) {
                                      setState(() {});
                                    },
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        _buildTableHeader('Country of Origin'),
                        _buildTableCell(
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.white.withOpacity(0.3)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedCountryCode,
                                isExpanded: true,
                                dropdownColor: Colors.grey[800],
                                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                                items: _countryOptions.map((m) {
                                  return DropdownMenuItem<String>(
                                    value: m['code']!,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      child: Text(m['label']!),
                                    ),
                                  );
                                }).toList(),
                                onChanged: (String? newValue) {
                                  if (newValue != null) {
                                    setState(() {
                                      _selectedCountryCode = newValue;
                                    });
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                // Selected Vehicle Info Display
                if (_selectedMake != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.green.withOpacity(0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.check_circle, color: Colors.green, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              'Selected Vehicle',
                              style: GoogleFonts.poppins(
                                fontWeight: FontWeight.w600,
                                color: Colors.green,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text('Make: $_selectedMake', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                        Text('Model: $_selectedModel', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                        Text('Year: $_selectedYear', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                  if (_selectedEngineCC != null)
                    Text('Engine: ${_selectedEngineCC}cc', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                        Text('Fuel Type: $_selectedFuelType', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                        Text('Transmission: $_selectedTransmission', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                        if (_chassisNoController.text.trim().isNotEmpty)
                          Text('Chassis No.: ${_chassisNoController.text.trim()}', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                        Text('Vehicle Type: $_selectedVehicleClass', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                        Text('Color: ${_isCustomColor ? _customColorController.text : _selectedColor}', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                        Text('Country of Origin: ${_countryOptions.firstWhere((c) => c['code'] == _selectedCountryCode)['label']}', style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary)),
                  if (_selectedSerialNumber != null)
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: GlassLiquidTheme.accentBlue.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: GlassLiquidTheme.accentBlue.withOpacity(0.5)),
                      ),
                      child: Text(
                        'S/N: $_selectedSerialNumber',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: GlassLiquidTheme.accentBlue,
                        ),
                      ),
                    ),
                  Text(
                    'CIF Value: \$${_selectedCifUSD?.toStringAsFixed(2)}',
                    style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.green),
                  ),
                ],
              ),
            ),
            
            // S/N Verification: only when editing an existing invoice (hidden while creating new).
            if (_selectedCifUSD != null && widget.invoice != null) ...[
              const SizedBox(height: 16),
              _buildSNVerificationSection(),
            ],
            const SizedBox(height: 16),
            _buildTextField(
              controller: _vehicleDescriptionController,
              label: 'Vehicle Description',
              icon: Icons.description,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter vehicle description';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildTextField(
                    controller: _quantityController,
                    label: 'Quantity',
                    icon: Icons.numbers,
                    keyboardType: TextInputType.number,
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Please enter quantity';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildTextField(
                    controller: _unitPriceController,
                    label: 'Unit Price (USD)',
                    icon: Icons.attach_money,
                    keyboardType: TextInputType.number,
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Please enter unit price';
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      ),
      ],
    ),
    );
  }

  Widget _buildVehicleClassSection() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
          Row(
            children: [
              Icon(Icons.category, color: GlassLiquidTheme.textPrimary),
              const SizedBox(width: 12),
        Text(
                'Vehicle Classification',
          style: GoogleFonts.poppins(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Select the vehicle class for accurate tax calculation:',
            style: GoogleFonts.poppins(
              color: GlassLiquidTheme.textSecondary,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _selectedVehicleClass,
            decoration: InputDecoration(
              labelText: 'Vehicle Class',
              labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFFFFAF0)),
              ),
              filled: true,
              fillColor: Colors.white.withOpacity(0.05),
            ),
            dropdownColor: const Color(0xFF1A1F3A),
            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
            items: const [
              DropdownMenuItem(value: 'Car', child: Text('Car')),
              DropdownMenuItem(value: 'Light Truck', child: Text('Light Truck')),
              DropdownMenuItem(value: 'Medium Truck', child: Text('Medium Truck')),
              DropdownMenuItem(value: 'Heavy Truck', child: Text('Heavy Truck')),
              DropdownMenuItem(value: 'Tractor Head', child: Text('Tractor Head')),
              DropdownMenuItem(value: 'Double/Single Cabin', child: Text('Double/Single Cabin')),
            ],
            onChanged: (value) {
              setState(() {
                _selectedVehicleClass = value ?? 'Car';
                if (_selectedVehicleClass == 'Car') {
                  _selectedTonnage = null;
                }
                // When switching class, reset duty/levy/reg-fee defaults to match it.
                _applyVehicleTaxCategoryDefaults();
              });
              _calculateTax();
            },
          ),
          if (_selectedVehicleClass != 'Car') ...[
            const SizedBox(height: 16),
            TextFormField(
              initialValue: _selectedTonnage?.toString() ?? '',
              decoration: InputDecoration(
                labelText: 'Tonnage (required for trucks)',
                labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFFFFFAF0)),
                ),
                filled: true,
                fillColor: Colors.white.withOpacity(0.05),
              ),
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
              keyboardType: TextInputType.number,
              validator: (value) {
                if (_selectedVehicleClass != 'Car' && (value == null || value.isEmpty)) {
                  return 'Please enter tonnage for trucks';
                }
                return null;
              },
              onChanged: (value) {
                _selectedTonnage = double.tryParse(value);
                _calculateTax();
          },
        ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _importDutyPctController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Import Duty %',
                      labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFFFFAF0)),
                      ),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.05),
                    ),
                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                    onChanged: (_) => setState(() => _calculateTax()),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _envLevyPctController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Environmental (Surcharge) %',
                      labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFFFFFAF0)),
                      ),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.05),
                    ),
                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                    onChanged: (_) => setState(() => _calculateTax()),
                  ),
                ),
              ],
        ),
      ],
        ],
      ),
    );
  }

  Widget _buildTaxBreakdownTable() {
    final rate = double.tryParse(_exchangeRateController.text) ?? 0.0;
    final cv = (_selectedCifUSD ?? 0.0) * rate;
    final category = _vehicleTaxCategory();
    final isCar = category == 'car';
    final idf = isCar ? cv * 0.01 : 0.0;
    final importDutyPct3 = isCar
        ? 25.0
        : (double.tryParse(_importDutyPctController.text) ?? 25.0);
    final importDuty = cv * (importDutyPct3 / 100.0);
    final wht = cv * 0.06;
    final infra = category == 'tractorHeadsAnd20Plus' ? 0.0 : cv * 0.015;
    final isEnvLevyApplicable = _isEnvironmentalLevyApplicable();
    final envPct3 = isCar
        ? 50.0
        : (double.tryParse(_envLevyPctController.text) ?? 20.0);
    final envLevy = isCar
        ? (isEnvLevyApplicable ? cv * (envPct3 / 100.0) : 0.0)
        : cv * (envPct3 / 100.0);
    final vatBase = cv + importDuty;
    final vat = vatBase * 0.18;
    final defaultRegFee =
        (category == 'sevenTonne' || category == 'tractorHeadsAnd20Plus')
            ? 1250000.0
            : 1500000.0;
    final regFee = double.tryParse(_registrationFeeController.text) ?? defaultRegFee;
    final stamp = double.tryParse(_stampDutyController.text) ?? 18000.0;
    final regForm = double.tryParse(_regFormController.text) ?? 35000.0;
    final totalTaxes = importDuty + vat + wht + envLevy + idf + infra + regFee + stamp + regForm;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.calculate, color: Colors.white),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(
                  'Tax Breakdown',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                    ),
                    Text(
                      'Exchange Rate: ${NumberFormat('#,##0.00').format(double.tryParse(_exchangeRateController.text) ?? 3834.56)} UGX/USD',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: GlassLiquidTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (_isCalculatingTax)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Exchange Rate Input
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white.withOpacity(0.2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Exchange Rate for Tax Calculation',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: GlassLiquidTheme.textSecondary,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _isExchangeRateLocked 
                                  ? Colors.orange.withOpacity(0.2) 
                                  : Colors.green.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _isExchangeRateLocked ? Colors.orange : Colors.green,
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isExchangeRateLocked ? Icons.lock : Icons.lock_open,
                                  size: 14,
                                  color: _isExchangeRateLocked ? Colors.orange : Colors.green,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _isExchangeRateLocked ? 'Locked' : 'Unlocked',
                                  style: GoogleFonts.poppins(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: _isExchangeRateLocked ? Colors.orange : Colors.green,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _exchangeRateController,
                              enabled: !_isExchangeRateLocked,
                              style: GoogleFonts.poppins(
                                color: _isExchangeRateLocked 
                                    ? GlassLiquidTheme.textTertiary 
                                    : GlassLiquidTheme.textPrimary,
                              ),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: 'UGX per USD',
                                labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
                                hintText: '3834.56',
                                hintStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
                                ),
                                disabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: Colors.white.withOpacity(0.2)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: BorderSide(color: Colors.orange),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: Icon(
                              _isExchangeRateLocked ? Icons.lock : Icons.lock_open,
                              color: _isExchangeRateLocked ? Colors.orange : Colors.green,
                              size: 24,
                            ),
                            tooltip: _isExchangeRateLocked ? 'Unlock to edit exchange rate' : 'Lock to prevent changes',
                            onPressed: _toggleExchangeRateLock,
                          ),
                          const SizedBox(width: 12),
                          ElevatedButton.icon(
                    onPressed: _calculateTax,
                    icon: const Icon(Icons.calculate),
                    label: Text('Calculate Tax', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_dutyFree || _includeTaxToUra) ...[
                  const SizedBox(height: 16),
                  // Tax breakdown table
                  Table(
                    columnWidths: const {
                      0: FlexColumnWidth(3),
                      1: FlexColumnWidth(2),
                    },
                    children: [
                      TableRow(
                        children: [
                          _buildTableHeader('Tax Component'),
                          _buildTableCellRight(Text('UGX', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      if (!_dutyFree) ...[
                      TableRow(
                        children: [
                          _buildTableCell(Text('CIF', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(cv)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      TableRow(
                        children: [
                          _buildTableCell(Text('Import Declaration Fees (1%)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(idf)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      TableRow(
                        children: [
                          _buildTableCell(Text('Import Duty ('
                              '{${_selectedVehicleClass == 'Car' ? '25' : (_importDutyPctController.text.isEmpty ? '25' : _importDutyPctController.text)}%}'
                              ')', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(importDuty)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      TableRow(
                        children: [
                          _buildTableCell(Text('VAT (18%)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(vat)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      TableRow(
                        children: [
                          _buildTableCell(Text('WHT (6%)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(wht)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      TableRow(
                        children: [
                          _buildTableCell(Text('Infrastructure Levy (1.5%)', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(infra)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      if (isEnvLevyApplicable)
                        TableRow(
                          children: [
                            _buildTableCell(Text('Environmental Levy ('
                                '{${_selectedVehicleClass == 'Car' ? '50' : (_envLevyPctController.text.isEmpty ? '50' : _envLevyPctController.text)}%}'
                                ')', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                            _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(envLevy)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                          ],
                        ),
                      ],
                      TableRow(
                        children: [
                          _buildTableCell(Text('Registration Fee', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(regFee)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      TableRow(
                        children: [
                          _buildTableCell(Text('Stamp Duty', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(stamp)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                      TableRow(
                        children: [
                          _buildTableCell(Text('Registration Form', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary))),
                          _buildTableCellRight(Text('${NumberFormat('#,##0.00').format(regForm)}', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary))),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Total
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.green.withOpacity(0.3)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(_dutyFree ? 'Duty fees' : 'Total Taxes & Fees', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 16)),
                        Text(
                          'UGX ${NumberFormat('#,##0.00').format(totalTaxes)}',
                          style: GoogleFonts.poppins(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 16),
                  Text(
                    'URA taxes are excluded for this invoice.\nTax components are not calculated.',
                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
  
  

  Widget _buildTaxRow(String label, double amount, {bool isCurrency = true, String currencyLabel = 'UGX'}) {
    final NumberFormat moneyFmt = NumberFormat('#,##0.00');
    final NumberFormat intFmt = NumberFormat('#,##0');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary),
          ),
          Text(
            () {
              if (!isCurrency && label.toLowerCase().contains('year')) {
                return intFmt.format(amount);
              }
              final formatted = moneyFmt.format(amount);
              return isCurrency ? '$currencyLabel $formatted' : formatted;
            }(),
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDualCurrencyRow({
    required String label,
    required double usd,
    required double ugx,
    bool showCurrencyPrefix = true,
  }) {
    final NumberFormat moneyFmt = NumberFormat('#,##0.00');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        children: [
          // Label left
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary),
            ),
          ),
          // USD center
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.center,
              child: Text(
                showCurrencyPrefix ? 'USD ${moneyFmt.format(usd)}' : moneyFmt.format(usd),
                style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary),
              ),
            ),
          ),
          // UGX right
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                showCurrencyPrefix ? 'UGX ${moneyFmt.format(ugx)}' : moneyFmt.format(ugx),
                style: GoogleFonts.poppins(fontSize: 14, color: GlassLiquidTheme.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionsCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flash_on, color: GlassLiquidTheme.textPrimary),
              const SizedBox(width: 12),
              Text(
                'Quick Actions',
                style: GoogleFonts.poppins(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: GlassLiquidTheme.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isCalculatingTax ? null : _calculateTax,
                  icon: _isCalculatingTax 
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Icon(Icons.calculate, size: 18),
                  label: Text(
                    _isCalculatingTax ? 'Calculating...' : 'Calculate Tax', 
                    style: GoogleFonts.poppins(fontSize: 12)
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    // Clear form action
                    setState(() {
                      _customerNameController.clear();
                      _customerEmailController.clear();
                      _customerPhoneController.clear();
                      _customerAddressController.clear();
                      _vehicleDescriptionController.clear();
                      _selectedMake = null;
                      _selectedModel = null;
                      _modelController.clear();
                      _modelSuffixController.clear();
                      _selectedYear = null;
                      _selectedEngineCC = null;
                      _selectedCifUSD = null;
                      _selectedSerialNumber = null;
                      _selectedFuelType = 'Petrol';
                      _selectedTransmission = 'Auto';
                      _selectedColor = 'White';
                      _isCustomColor = false;
                      _customColorController.clear();
                      _selectedCountryCode = 'JP';
                      _selectedVehicleClass = 'Car';
                      _chassisNoController.clear();
                      _taxResult = null;
                    });
                  },
                  icon: const Icon(Icons.clear, size: 18),
                  label: Text('Clear Form', style: GoogleFonts.poppins(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
            ],
          ),
          // Preview button disabled - invoice is always shown when saved
          const SizedBox(height: 16),
          // Notes field
          _buildTextField(
            controller: _notesController,
            label: 'Additional Notes (Optional)',
            icon: Icons.note,
            maxLines: 2,
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      validator: validator,
      style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
        prefixIcon: Icon(icon, color: GlassLiquidTheme.textPrimary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFFFFFAF0)),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Colors.red),
        ),
        filled: true,
        fillColor: const Color(0xFF0A0E21),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    );
  }

  Widget _buildPhoneNumberField() {
    return Row(
      children: [
        // Country code input field
        Container(
          width: 100,
          child: TextFormField(
            initialValue: '+256', // Uganda country code
            keyboardType: TextInputType.phone,
            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
            decoration: InputDecoration(
              labelText: 'Code',
              labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
              prefixIcon: Icon(Icons.flag, color: GlassLiquidTheme.textPrimary),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFFFFAF0)),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Colors.red),
              ),
              filled: true,
              fillColor: const Color(0xFF0A0E21),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Phone number input
        Expanded(
          child: TextFormField(
            controller: _customerPhoneController,
            keyboardType: TextInputType.phone,
            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
            decoration: InputDecoration(
              labelText: 'Phone Number',
              labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
              prefixIcon: Icon(Icons.phone, color: GlassLiquidTheme.textPrimary),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFFFFAF0)),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Colors.red),
              ),
              filled: true,
              fillColor: const Color(0xFF0A0E21),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ),
      ],
    );
  }

  // Quick Actions Methods
  void _previewInvoice() async {
    final hasModel = (_selectedModel?.isNotEmpty ?? false) || _modelController.text.trim().isNotEmpty;
    if (_selectedMake == null || !hasModel || _selectedYear == null || _selectedCifUSD == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a vehicle and calculate tax before previewing'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() {
      _isPreviewing = true;
    });

    try {
      // Create a temporary invoice object for preview
      final previewInvoice = _createPreviewInvoice();
      
      // Navigate to invoice detail screen for preview
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => InvoiceDetailScreen(invoice: previewInvoice),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error generating preview: ${e.toString()}'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() {
        _isPreviewing = false;
      });
    }
  }

  Invoice _createPreviewInvoice() {
    final customer = _getCurrentCustomer();
    
    // Generate preview invoice number if creating new invoice
    String previewInvoiceNumber = widget.invoice?.invoiceNumber ?? '';
    if (previewInvoiceNumber.isEmpty) {
      previewInvoiceNumber = 'PREVIEW-${DateTime.now().millisecondsSinceEpoch}';
    }
    
    // Gather phase two inputs
    final plates = _includePhaseTwo ? (double.tryParse(_numberPlateController.text) ?? 714300.0) : 0.0;
    final insurance = _includePhaseTwo ? (double.tryParse(_thirdPartyInsuranceController.text) ?? 0.0) : 0.0;
    final agent = _includePhaseTwo ? (double.tryParse(_agentFeesController.text) ?? 400000.0) : 0.0;
    final uraTaxes = _phaseTwoUraTaxesTotal();
    final secondInstallment = uraTaxes + plates + insurance + agent;

    // Build line items for a consistent preview list
    final items = _buildInvoiceItems();
    
    // Build detailed notes that include Phase 1 Rate and other details
    final detailedNotes = _buildDetailedNotes(customer);
    // Append user notes if any
    final finalNotes = _notesController.text.trim().isNotEmpty 
        ? '$detailedNotes\n\n=== USER NOTES ===\n${_notesController.text.trim()}'
        : detailedNotes;

    // Create a temporary invoice object with current form data
    return Invoice(
      id: widget.invoice?.id,
      invoiceNumber: previewInvoiceNumber,
      invoiceDate: DateTime.tryParse(_invoiceDateController.text) ?? DateTime.now(),
      dueDate: DateTime.tryParse(_dueDateController.text) ??
          _addWorkingDays(DateTime.tryParse(_invoiceDateController.text) ?? DateTime.now(), 5),
      status: widget.invoice?.status ?? InvoiceStatus.draft,
      customerId: customer?.id ?? 0,
      customer: customer,
      vehicleMake: _selectedMake ?? '',
      vehicleModel: _modelController.text.trim().isEmpty ? (_selectedModel ?? '') : _modelController.text.trim(),
      vehicleModelSuffix: _modelSuffixController.text.trim(),
      vehicleYear: _selectedYear ?? 0,
      chassisNo: _chassisNoController.text.trim(),
      engineSize: _selectedEngineCC?.toString() ?? '',
      fuelType: _selectedFuelType,
      transmission: _selectedTransmission,
      color: _isCustomColor ? _customColorController.text.trim() : _selectedColor,
      countryOfOrigin: _selectedCountryCode,
      carPriceUSD: _selectedCifUSD ?? 0.0,
      exchangeRate: double.tryParse(_exchangeRateController.text) ?? 3834.56,
      taxesURA: uraTaxes,
      firstInstallmentUGX: _phaseOneTotal(),
      numberPlatesFee: plates,
      thirdPartyInsurance: insurance,
      agencyFees: agent,
      secondInstallmentUGX: secondInstallment,
      items: items,
      totalAmount: _calculateTotalAmount(),
      paidAmount: widget.invoice?.paidAmount ?? 0.0,
      notes: finalNotes,
      dutyFree: _dutyFree,
      invoiceType: widget.invoice?.invoiceType ??
          (widget.type == InvoiceType.quotation ? InvoiceType.carSale : InvoiceType.invoice),
      isFinalized: widget.invoice?.isFinalized ?? false,
    );
  }

  Customer? _getCurrentCustomer() {
    if (widget.customer != null) {
      return widget.customer;
    }
    
    // Create customer from form data
    final name = _customerNameController.text.trim();
    final email = _customerEmailController.text.trim();
    final phone = _customerPhoneController.text.trim();
    final address = _customerAddressController.text.trim();
    
    if (name.isEmpty) return null;
    
    return Customer(
      id: widget.customer?.id,
      name: name,
      email: email.isNotEmpty ? email : '',
      phone: phone.isNotEmpty ? phone : '',
      address: address.isNotEmpty ? address : '',
      createdAt: widget.customer?.createdAt ?? DateTime.now(),
    );
  }

  double _calculateTotalAmount() {
    if (_selectedCifUSD == null) return 0.0;

    // IMPORTANT:
    // CIF is a reference-only value used for URA tax computation and must NOT be included in totals.
    // Keep totals aligned with saved invoice totals: sum billable line items (excluding CIF reference item).
    final items = _buildInvoiceItems();
    bool isCifReference(InvoiceItem item) {
      final name = item.productName.trim().toLowerCase();
      final desc = item.description.trim().toLowerCase();
      return name.startsWith('cif') && desc.contains('reference');
    }

    double total = 0.0;
    for (final item in items.where((i) => !isCifReference(i))) {
      total += item.lineTotal;
    }
    return total;
  }
}