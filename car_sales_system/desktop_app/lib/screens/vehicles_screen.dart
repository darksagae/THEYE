import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_ui/theme.dart';
import '../providers/vehicle_provider.dart';
import '../models/vehicle.dart';
import '../widgets/glass_container.dart';
import 'vehicles/vehicle_form_screen.dart';
import 'vehicles/vehicle_detail_screen.dart';

class VehiclesScreen extends StatefulWidget {
  const VehiclesScreen({super.key});

  @override
  State<VehiclesScreen> createState() => _VehiclesScreenState();
}

class _VehiclesScreenState extends State<VehiclesScreen> {
  @override
  void initState() {
    super.initState();
    _loadVehicles();
  }

  void _loadVehicles() {
    Provider.of<VehicleProvider>(context, listen: false).loadVehicles();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(color: GlassLiquidTheme.currentBackground),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),
                const SizedBox(height: 24),
                _buildSearchAndFilters(),
                const SizedBox(height: 24),
                Expanded(child: _buildVehiclesList()),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => const VehicleFormScreen()),
          ).then((_) => _loadVehicles());
        },
        backgroundColor: Colors.green,
        child: FaIcon(FontAwesomeIcons.plus, color: GlassLiquidTheme.textPrimary),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Icon(FontAwesomeIcons.car, size: 32, color: GlassLiquidTheme.textPrimary),
        const SizedBox(width: 12),
        Text(
          'Vehicle Inventory',
          style: GoogleFonts.poppins(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        const Spacer(),
        Consumer<VehicleProvider>(
          builder: (context, vehicleProvider, child) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: GlassLiquidTheme.surfaceChip,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${vehicleProvider.vehicles.length} vehicles',
                style: GoogleFonts.poppins(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSearchAndFilters() {
    return Consumer<VehicleProvider>(
      builder: (context, vehicleProvider, child) {
        return Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: GlassLiquidTheme.surfacePanel,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: GlassLiquidTheme.surfaceChip),
              ),
              child: TextField(
                onChanged: (value) => vehicleProvider.searchVehicles(value),
                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Search vehicles...',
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
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: GlassLiquidTheme.surfacePanel,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<VehicleStatus>(
                        value: vehicleProvider.statusFilter,
                        hint: Text(
                          'All Status',
                          style: GoogleFonts.poppins(
                            color: GlassLiquidTheme.textTertiary,
                          ),
                        ),
                        dropdownColor: Colors.grey[800],
                        style: GoogleFonts.poppins(
                          color: GlassLiquidTheme.textPrimary,
                        ),
                        items: [
                          DropdownMenuItem<VehicleStatus>(
                            value: null,
                            child: Text('All Status'),
                          ),
                          DropdownMenuItem<VehicleStatus>(
                            value: VehicleStatus.inStock,
                            child: Text('In Stock'),
                          ),
                          DropdownMenuItem<VehicleStatus>(
                            value: VehicleStatus.outOfStock,
                            child: Text('Out of Stock'),
                          ),
                          DropdownMenuItem<VehicleStatus>(
                            value: VehicleStatus.sold,
                            child: Text('Sold'),
                          ),
                          DropdownMenuItem<VehicleStatus>(
                            value: VehicleStatus.reserved,
                            child: Text('Reserved'),
                          ),
                        ],
                        onChanged: (value) =>
                            vehicleProvider.filterByStatus(value),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildVehiclesList() {
    return Consumer<VehicleProvider>(
      builder: (context, vehicleProvider, child) {
        if (vehicleProvider.isLoading) {
          return Center(
            child: CircularProgressIndicator(color: GlassLiquidTheme.textPrimary),
          );
        }

        if (vehicleProvider.vehicles.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FaIcon(
                  FontAwesomeIcons.car,
                  size: 64,
                  color: GlassLiquidTheme.textTertiary,
                ),
                const SizedBox(height: 16),
                Text(
                  'No vehicles in inventory',
                  style: GoogleFonts.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: GlassLiquidTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Add your first vehicle to get started',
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
          itemCount: vehicleProvider.vehicles.length,
          itemBuilder: (context, index) {
            final vehicle = vehicleProvider.vehicles[index];
            return _buildVehicleCard(vehicle);
          },
        );
      },
    );
  }

  Widget _buildVehicleCard(Vehicle vehicle) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: GlassContainer(
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => VehicleDetailScreen(vehicle: vehicle),
              ),
            ).then((_) => _loadVehicles());
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                // The vehicle's own first photograph, where the salesperson
                // added one. Every row carried the same generic car icon
                // before this, which told the eye nothing: a forecourt of
                // twenty identical badges is harder to read than a list of
                // names, and the photographs were already being saved.
                //
                // Falls back to that icon when there is no picture, so a
                // dealer who photographs nothing sees exactly what they see
                // now.
                _VehicleThumb(path: vehicle.images?.firstOrNull),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vehicle.name,
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: GlassLiquidTheme.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${vehicle.make} ${vehicle.model} (${vehicle.year})',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: GlassLiquidTheme.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (vehicle.color.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Color: ${vehicle.color}',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: GlassLiquidTheme.textSecondary,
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _getVehicleStatusColor(
                          vehicle.status,
                        ).withOpacity(0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        vehicle.status.name.toUpperCase(),
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: _getVehicleStatusColor(vehicle.status),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      vehicle.formattedPriceUSD,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Mileage: ${vehicle.mileage} km',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: GlassLiquidTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _getVehicleStatusColor(VehicleStatus status) {
    switch (status) {
      case VehicleStatus.inStock:
        return Colors.green;
      case VehicleStatus.outOfStock:
        return Colors.red;
      case VehicleStatus.sold:
        return GlassLiquidTheme.accentBlue;
      case VehicleStatus.reserved:
        return Colors.orange;
    }
  }
}

/// A vehicle's photograph, or the car badge when it has none.
///
/// `cacheWidth` for the same reason `PictureTile` carries it: a forecourt
/// photograph off a phone is several thousand pixels wide, and decoding one of
/// those at full size for a 50-pixel circle costs tens of megabytes -- twenty
/// rows of that is how a cheap machine runs out of memory.
class _VehicleThumb extends StatelessWidget {
  const _VehicleThumb({this.path});

  final String? path;

  static const _size = 50.0;

  @override
  Widget build(BuildContext context) {
    final p = path;
    final has = p != null && p.trim().isNotEmpty && File(p).existsSync();

    if (!has) {
      return Container(
        width: _size,
        height: _size,
        decoration: BoxDecoration(
          color: GlassLiquidTheme.accentBlue.withOpacity(0.2),
          borderRadius: BorderRadius.circular(_size / 2),
        ),
        child: Center(
          child: FaIcon(
            FontAwesomeIcons.car,
            color: GlassLiquidTheme.accentBlue,
            size: 20,
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(_size / 2),
      child: Image.file(
        File(p),
        width: _size,
        height: _size,
        fit: BoxFit.cover,
        cacheWidth: (_size * MediaQuery.devicePixelRatioOf(context)).round(),
        // An existing file can still fail to decode -- a renamed .txt, a
        // truncated copy -- and a broken-image glyph in a list of stock reads
        // as a fault in the product.
        errorBuilder: (context, _, __) => const _VehicleThumb(),
      ),
    );
  }
}
