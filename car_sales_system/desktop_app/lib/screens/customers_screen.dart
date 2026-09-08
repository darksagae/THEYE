import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_ui/theme.dart';
import 'dart:io';
import '../providers/customer_provider.dart';
import '../models/customer.dart';
import '../utils/uganda_formatters.dart';
import '../utils/email_display.dart';
import 'customer_form_screen.dart';
import 'customer_detail_screen.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  int? _hoveredIndex;
  @override
  void initState() {
    super.initState();
    _loadCustomers();
  }

  void _loadCustomers() {
    Provider.of<CustomerProvider>(context, listen: false).loadCustomers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadCustomers();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return Scaffold(
          body: Container(
            decoration: BoxDecoration(
              gradient: themeProvider.backgroundGradient,
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(),
                    const SizedBox(height: 24),
                    _buildSearchBar(),
                    const SizedBox(height: 24),
                    Expanded(
                      child: _buildCustomersList(),
                    ),
                  ],
                ),
              ),
            ),
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const CustomerFormScreen(),
                ),
              ).then((_) => _loadCustomers());
            },
            backgroundColor: GlassLiquidTheme.accentBlue,
            child: const FaIcon(
              FontAwesomeIcons.plus,
              color: Colors.white,
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: GlassLiquidTheme.surfacePanel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: GlassLiquidTheme.borderStandard,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(
              Icons.people,
              size: 28,
              color: GlassLiquidTheme.textPrimary,
            ),
            const SizedBox(width: 12),
            Text(
              'Customers',
              style: GoogleFonts.poppins(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                color: GlassLiquidTheme.textPrimary,
              ),
            ),
            const Spacer(),
            Consumer<CustomerProvider>(
              builder: (context, customerProvider, child) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: GlassLiquidTheme.surfaceChip,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: GlassLiquidTheme.borderStandard),
                  ),
                  child: Text(
                    '${customerProvider.customers.length} customers',
                    style: GoogleFonts.poppins(
                      color: GlassLiquidTheme.textPrimary,
                      fontWeight: FontWeight.w500,
                      fontSize: 12,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Consumer<CustomerProvider>(
      builder: (context, customerProvider, child) {
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: GlassLiquidTheme.surfacePanel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: GlassLiquidTheme.borderStandard,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
            onChanged: (value) => customerProvider.searchCustomers(value),
            style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
            decoration: InputDecoration(
              hintText: 'Search customers...',
              hintStyle: GoogleFonts.poppins(
                color: GlassLiquidTheme.textTertiary,
              ),
              border: InputBorder.none,
              prefixIcon: FaIcon(
                FontAwesomeIcons.magnifyingGlass,
                color: GlassLiquidTheme.textSecondary,
                size: 16,
              ),
            ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCustomersList() {
    return Consumer<CustomerProvider>(
      builder: (context, customerProvider, child) {
        if (customerProvider.isLoading) {
          return Center(
            child: CircularProgressIndicator(
              color: GlassLiquidTheme.accentBlue,
            ),
          );
        }

        if (customerProvider.customers.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FaIcon(
                  FontAwesomeIcons.users,
                  size: 64,
                  color: GlassLiquidTheme.textTertiary,
                ),
                const SizedBox(height: 16),
                Text(
                  'No customers found',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: GlassLiquidTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
            Text(
                  'Add your first customer to get started',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          itemCount: customerProvider.customers.length,
          itemBuilder: (context, index) {
            final customer = customerProvider.customers[index];
            return _buildCustomerCard(customer);
          },
        );
      },
    );
  }

  Widget _buildCustomerCard(Customer customer) {
    final index = Provider.of<CustomerProvider>(context, listen: false).customers.indexOf(customer);
    final isHover = _hoveredIndex == index;
    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredIndex = index),
      onExit: (_) => setState(() => _hoveredIndex = null),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: isHover ? GlassLiquidTheme.hoverFill : GlassLiquidTheme.surfacePanel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isHover ? GlassLiquidTheme.hoverBorder : GlassLiquidTheme.borderStandard,
          ),
        ),
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => CustomerDetailScreen(customer: customer),
              ),
            ).then((_) => _loadCustomers());
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: isHover ? GlassLiquidTheme.hoverSurfaceTint : GlassLiquidTheme.surfaceChip,
                    borderRadius: BorderRadius.circular(25),
                  ),
                  child: ClipOval(
                    child: customer.profileImage.isNotEmpty
                        ? Image.file(
                            File(customer.profileImage),
                            width: 50,
                            height: 50,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return Container(
                                decoration: BoxDecoration(
                                  color: GlassLiquidTheme.surfaceChip,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: FaIcon(
                                    FontAwesomeIcons.user,
                                    color: GlassLiquidTheme.textSecondary,
                                    size: 20,
                                  ),
                                ),
                              );
                            },
                          )
                        : Container(
                            decoration: BoxDecoration(
                              color: GlassLiquidTheme.surfaceChip,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: FaIcon(
                                FontAwesomeIcons.user,
                                color: GlassLiquidTheme.textSecondary,
                                size: 20,
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        customer.name,
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isHover ? GlassLiquidTheme.hoverForeground : GlassLiquidTheme.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        displayEmailOrNa(customer.email),
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          color: isHover ? GlassLiquidTheme.hoverForegroundMuted : GlassLiquidTheme.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (customer.phone.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            FaIcon(
                              FontAwesomeIcons.phone,
                              size: 12,
                              color: isHover ? GlassLiquidTheme.hoverForegroundMuted : GlassLiquidTheme.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                customer.phone,
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  color: isHover ? GlassLiquidTheme.hoverForegroundMuted : GlassLiquidTheme.textSecondary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (customer.company.isNotEmpty) ...[
                        const SizedBox(height: 4),
                          Text(
                          customer.company,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                              color: isHover ? GlassLiquidTheme.hoverForegroundMuted : GlassLiquidTheme.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: customer.isActive ? Colors.green.withOpacity(0.2) : Colors.red.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            customer.isActive ? 'Active' : 'Inactive',
                            style: GoogleFonts.poppins(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: customer.isActive ? Colors.green : Colors.red,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Delete button - visible to all users (or make it admin-only if needed)
                        GestureDetector(
                          onTap: () => _confirmDeleteCustomer(context, customer),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.red.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.red.withOpacity(0.3)),
                            ),
                            child: FaIcon(
                              FontAwesomeIcons.trash,
                              size: 14,
                              color: Colors.red,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      UgandaFormatters.formatCurrency(customer.totalSpent),
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isHover ? GlassLiquidTheme.hoverForeground : GlassLiquidTheme.textPrimary,
                      ),
                    ),
                    if (customer.totalInvoices > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${customer.totalInvoices} invoice${customer.totalInvoices == 1 ? '' : 's'}',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: isHover ? GlassLiquidTheme.hoverForegroundMuted : GlassLiquidTheme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Confirm and delete customer
  Future<void> _confirmDeleteCustomer(BuildContext context, Customer customer) async {
    // Check if customer has invoices
    bool hasInvoices = customer.totalInvoices > 0;
    
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: GlassLiquidTheme.surfaceDialog,
        title: Text(
          'Delete Customer',
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to delete "${customer.name}"?',
              style: GoogleFonts.poppins(
                color: GlassLiquidTheme.textSecondary,
              ),
            ),
            if (hasInvoices) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.withOpacity(0.5)),
                ),
                child: Row(
                  children: [
                    FaIcon(
                      FontAwesomeIcons.triangleExclamation,
                      color: Colors.orange,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Warning: This customer has ${customer.totalInvoices} invoice${customer.totalInvoices == 1 ? '' : 's'}. Deleting this customer will also delete all associated invoices, payments, and related data.',
                        style: GoogleFonts.poppins(
                          color: Colors.orange,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'This action cannot be undone.',
              style: GoogleFonts.poppins(
                color: Colors.red,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.poppins(
                color: GlassLiquidTheme.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Delete',
              style: GoogleFonts.poppins(
                color: Colors.red,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final provider = Provider.of<CustomerProvider>(context, listen: false);
      final id = customer.id;
      
      if (id != null) {
        // Show loading indicator
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Deleting customer...',
                style: GoogleFonts.poppins(),
              ),
              backgroundColor: GlassLiquidTheme.accentBlue,
              duration: const Duration(seconds: 1),
            ),
          );
        }

        final success = await provider.deleteCustomer(id);
        
        if (context.mounted) {
          if (success) {
            // Reload customers to refresh the list
            _loadCustomers();
            
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '✅ Customer "${customer.name}" deleted successfully',
                  style: GoogleFonts.poppins(),
                ),
                backgroundColor: Colors.green,
                duration: const Duration(seconds: 2),
              ),
            );
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '❌ Failed to delete customer',
                  style: GoogleFonts.poppins(),
                ),
                backgroundColor: Colors.red,
                duration: const Duration(seconds: 2),
              ),
            );
          }
        }
      } else {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '❌ Invalid customer ID',
                style: GoogleFonts.poppins(),
              ),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '❌ Error deleting customer: ${e.toString()}',
              style: GoogleFonts.poppins(),
            ),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }
}
