import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'models.dart';
import 'offline_map_cache.dart';

/// "Tüm Harita" – single OpenStreetMap view showing all registered family members,
/// homes, cars, laptops and phones as coloured icons plus battery level.
///
/// Opened from the app bar "Tüm Harita" button in main.dart.
class FamilyRadarMapScreen extends StatefulWidget {
  final List<RegisteredItem> items;
  final void Function(RegisteredItem item);

  const FamilyRadarMapScreen({
    super.key,
    required this.items,
    required this.onAddItem,
  });

  @override
  State<FamilyRadarMapScreen> createState() => _FamilyRadarMapScreenState();
}

class _FamilyRadarMapScreenState extends State<FamilyRadarMapScreen> {
  static const String _tileUrlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const LatLng _defaultCenter = LatLng(50.1109, 8.6821);

  List<Marker> _buildMarkers(List<RegisteredItem> items) {
    final markers = <Marker>[];
    for (final item in items) {
      final lat = item.lat ?? _defaultCenter.latitude;
      final lng = item.lng ?? _defaultCenter.longitude;
      final color = _getItemColor(item.category);
      markers.add(
        Marker(
          point: LatLng(lat, lng),
          width: 46,
          height: 46,
          child: Icon(Icons.location_on, color: color, size: 40),
        ),
      );
      // Battery label under the marker.
      markers.add(
        Marker(
          point: LatLng(lat, lng),
          width: 46,
          height: 18,
          child: Text(
            '${item.battery}%',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
          ),
        ),
      );
    }
    return markers;
  }

  static Color _getItemColor(ItemCategory c) {
    switch (c) {
      case ItemCategory.kisi:
        return const Color(0xFF4ADE80);
      case ItemCategory.evIci:
        return const Color(0xFF2AA8A8);
      case ItemCategory.evKapisi:
        return const Color(0xFFF59E0B);
      case ItemCategory.araba:
        return const Color(0xFFF59E0B);
      case ItemCategory.laptopPc:
        return const Color(0xFF7E57C2);
      case ItemCategory.cepTelefonu:
        return const Color(0xFF2AA8A8);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final center = LatLng(
      items.isNotEmpty ? items.first.lat ?? _defaultCenter.latitude : _defaultCenter.latitude,
      items.isNotEmpty ? items.first.lng ?? _defaultCenter.longitude : _defaultCenter.longitude,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tüm Harita'),
        actions: [
          IconButton(
            tooltip: 'Kapat',
            icon: const Icon(Icons.map, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF0E2923).withValues(alpha: 0.80),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white24),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.map, size: 24, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${items.length} kayıtlı kişi, ev, araba, laptop ve cep telefonu',
                      style: const TextStyle(fontSize: 13, color: Colors.white70),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: FlutterMap(
                options: MapOptions(initialCenter: center, initialZoom: 12),
                children: [
                  TileLayer(
                    urlTemplate: _tileUrlTemplate,
                    userAgentPackageName: 'com.familyr.family_r',
                    tileProvider: OfflineMapTileProvider(),
                  ),
                  MarkerLayer(markers: _buildMarkers(items)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 46),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF2AA8A8),
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_location),
        label: const Text('Yeni Ekle'),
        onPressed: () {
          widget.onAddItem(
            RegisteredItem(
              id: '${DateTime.now().millisecondsSinceEpoch}',
              name: 'Yeni Kişi',
              category: ItemCategory.kisi,
              subtitle: 'Kayıtlı Cihaz',
              status: 'Çevrimiçi',
              lat: center.latitude,
              lng: center.longitude,
            ),
          );
        },
      ),
    );
  }
}
