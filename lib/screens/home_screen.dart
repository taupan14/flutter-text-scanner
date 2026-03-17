import 'package:flutter/material.dart';
import '../models/template.dart';
import '../models/scan_result.dart';
import '../services/database_service.dart';
import '../services/export_service.dart';
import '../services/activation_service.dart';
import '../screens/camera_screen.dart';
import 'package:intl/intl.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final DatabaseService _databaseService = DatabaseService();
  final ExportService _exportService = ExportService();
  final ActivationService _activationService = ActivationService();

  List<Template> _templates = [];
  List<ScanResult> _scanResults = [];
  bool _isLoading = true;
  bool _isExporting = false;

  late TabController _tabController;
  Set<String> _selectedItems = {};

  // FIX #1: Flag untuk mencegah setState setelah dispose
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _tabController.dispose();
    super.dispose();
  }

  // Helper: setState yang aman, tidak akan jalan setelah dispose
  void _safeSetState(VoidCallback fn) {
    if (!_isDisposed && mounted) {
      setState(fn);
    }
  }

  Future<void> _loadData() async {
    _safeSetState(() => _isLoading = true);

    try {
      final templates = await _databaseService.getTemplates();
      // FIX #2: getDeviceId() bisa return null — guard dengan fallback
      final deviceId = await _activationService.getDeviceId();
      final results = deviceId.isNotEmpty
          ? await _databaseService.getScanResults(deviceId)
          : <ScanResult>[];

      _safeSetState(() {
        _templates = templates;
        _scanResults = results;
        _isLoading = false;
      });
    } catch (e) {
      // print('Error loading data: $e');
      _safeSetState(() => _isLoading = false);
      _showMessage('Gagal memuat data', isError: true);
    }
  }

  Future<void> _exportToExcel() async {
    if (_scanResults.isEmpty) {
      _showMessage('Tidak ada data untuk di-export', isError: true);
      return;
    }

    if (_isExporting) {
      // print('Export already in progress, skipping...');
      return;
    }

    _safeSetState(() => _isExporting = true);

    // FIX #3: Simpan referensi context sebelum async gap
    // final scaffoldMessenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    bool dialogOpen = false;

    try {
      print('\n========== STARTING CSV EXPORT ==========');

      if (!mounted) return;

      // Tampilkan progress dialog
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => PopScope(
          // FIX #4: WillPopScope deprecated di Flutter 3.x ke atas → pakai PopScope
          canPop: false,
          child: AlertDialog(
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text('Membuat file CSV...\n${_scanResults.length} data'),
              ],
            ),
          ),
        ),
      ).then((_) => dialogOpen = false);
      dialogOpen = true;

      final filePath = await _exportService.exportToCsv(_scanResults);
      print('Export successful: $filePath');

      // FIX #5: Tutup dialog hanya jika masih terbuka & widget masih mounted
      if (dialogOpen && mounted && navigator.canPop()) {
        navigator.pop();
        dialogOpen = false;
      }

      if (mounted) {
        await _showExportSuccessDialog(filePath);
      }

      if (mounted) {
        final shouldDelete = await _showDeleteConfirmation();
        if (shouldDelete == true) {
          await _deleteAllData();
        }
      }
    } catch (e, stackTrace) {
      print('Export error: $e');
      print('Stack trace: $stackTrace');

      // FIX #6: Tutup dialog dengan aman di catch block
      if (dialogOpen && mounted && navigator.canPop()) {
        navigator.pop();
        dialogOpen = false;
      }

      if (mounted) {
        _showDetailedErrorDialog(e.toString());
      }
    } finally {
      _safeSetState(() => _isExporting = false);
    }
  }

  Future<void> _showExportSuccessDialog(String filePath) async {
    // FIX #7: Guard jika filePath kosong / tidak ada separator '/'
    final parts = filePath.split('/');
    final fileName = parts.isNotEmpty ? parts.last : filePath;

    String locationDesc;
    if (filePath.contains('/storage/emulated/0/Download')) {
      locationDesc = 'Download folder';
    } else if (filePath.contains('/storage/emulated/0/Downloads')) {
      locationDesc = 'Downloads folder';
    } else if (filePath.contains('Android/data')) {
      locationDesc =
          'OCR Scanner/Documents folder\n(Buka: File Manager → Android → data → [app] → files → Documents)';
    } else {
      locationDesc = 'App folder';
    }

    if (!mounted) return;

    return showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: Colors.green, size: 32),
            SizedBox(width: 12),
            Flexible(
                child: Text(
                    'Export Berhasil!')), // FIX #8: Flexible agar tidak overflow
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'File berhasil di-export:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey[300]!),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Total: ${_scanResults.length} data',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Lokasi: $locationDesc',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[600],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _showDetailedErrorDialog(String error) async {
    String errorMessage = 'Terjadi kesalahan saat export';
    String suggestion = 'Coba lagi atau restart aplikasi';

    if (error.contains('storage') || error.contains('Storage')) {
      errorMessage = 'Error menyimpan file';
      suggestion = 'Pastikan ada ruang penyimpanan cukup';
    } else if (error.contains('space')) {
      errorMessage = 'Storage penuh';
      suggestion = 'Kosongkan ruang penyimpanan device';
    }

    if (!mounted) return;

    return showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.error_outline, color: Colors.red, size: 32),
            SizedBox(width: 12),
            Text('Export Gagal'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              errorMessage,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              suggestion,
              style: const TextStyle(fontSize: 14),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showDeleteConfirmation() async {
    if (!mounted) return null;

    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Data?'),
        content: const Text(
          'Data sudah berhasil di-export.\n\nHapus data dari database?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Tidak'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Ya, Hapus'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteAllData() async {
    try {
      // FIX #9: Guard deviceId null
      final deviceId = await _activationService.getDeviceId();
      if (deviceId.isEmpty) {
        _showMessage('Gagal mendapatkan device ID', isError: true);
        return;
      }
      await _databaseService.deleteAllScanResults(deviceId);
      _showMessage('Data berhasil dihapus');
      _loadData();
    } catch (e) {
      print('Error deleting data: $e');
      _showMessage('Gagal menghapus data', isError: true);
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedItems.isEmpty) {
      _showMessage('Pilih data yang akan dihapus', isError: true);
      return;
    }

    if (!mounted) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi'),
        content: Text('Hapus ${_selectedItems.length} data?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        // FIX #10: Salin list sebelum clear, karena _selectedItems bisa berubah
        final itemsToDelete = List<String>.from(_selectedItems);
        await _databaseService.deleteScanResults(itemsToDelete);
        _safeSetState(() => _selectedItems.clear());
        _showMessage('Data berhasil dihapus');
        _loadData();
      } catch (e) {
        print('Error deleting selected: $e');
        _showMessage('Gagal menghapus data', isError: true);
      }
    }
  }

  void _showMessage(String message, {bool isError = false, int duration = 3}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : Colors.green,
        duration: Duration(seconds: duration),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('OCR Scanner'),
        // Pendekatan MANUAL: tombol refresh muncul saat di tab History
        actions: [
          AnimatedBuilder(
            animation: _tabController,
            builder: (context, _) {
              if (_tabController.index != 1) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh History',
                onPressed: _isLoading ? null : _loadData,
              );
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.blue.shade900,
          unselectedLabelColor: Colors.grey[600],
          indicatorColor: Colors.blue.shade900,
          tabs: const [
            Tab(text: 'Templates', icon: Icon(Icons.grid_view)),
            Tab(text: 'History', icon: Icon(Icons.history)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildTemplatesTab(),
          _buildHistoryTab(),
        ],
      ),
    );
  }

  Widget _buildTemplatesTab() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_templates.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.grid_view, size: 80, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              'Tidak ada template',
              style: TextStyle(fontSize: 18, color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: 1.2,
      ),
      itemCount: _templates.length,
      itemBuilder: (context, index) {
        // FIX #11: Guard index out of range (jika _templates berubah saat build)
        if (index >= _templates.length) return const SizedBox.shrink();

        final template = _templates[index];
        return Card(
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: InkWell(
            onTap: () async {
              final savedCount = await Navigator.push<int>(
                context,
                MaterialPageRoute(
                  builder: (context) => CameraScreen(template: template),
                ),
              );

              if (!mounted) return;

              // Pendekatan OTOMATIS:
              // Selalu reload data saat kembali dari CameraScreen.
              // Jika ada data yang tersimpan (savedCount > 0), langsung
              // pindah ke tab History agar user langsung melihat hasilnya.
              await _loadData();
              if ((savedCount ?? 0) > 0) {
                _tabController.animateTo(1); // pindah ke tab History
              }
            },
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.qr_code_scanner,
                    size: 40,
                    color: Colors.blue.shade900,
                  ),
                  const SizedBox(height: 13),
                  Text(
                    template.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHistoryTab() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_scanResults.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history, size: 80, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              'Belum ada riwayat scan',
              style: TextStyle(fontSize: 18, color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        // Summary card
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.blue[50],
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Column(
                children: [
                  Text(
                    '${_scanResults.length}',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Colors.blueAccent,
                    ),
                  ),
                  const Text('Total Scan'),
                ],
              ),
              if (_selectedItems.isNotEmpty)
                Column(
                  children: [
                    Text(
                      '${_selectedItems.length}',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.green,
                      ),
                    ),
                    const Text('Terpilih'),
                  ],
                ),
            ],
          ),
        ),

        // Action buttons
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isExporting ? null : _exportToExcel,
                  icon: _isExporting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.file_download),
                  label: Text(_isExporting ? 'Exporting...' : 'Export CSV'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              if (_selectedItems.isNotEmpty) ...[
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: _deleteSelected,
                  icon: const Icon(Icons.delete),
                  label: Text('(${_selectedItems.length})'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 8),

        // List
        Expanded(
          child: ListView.builder(
            itemCount: _scanResults.length,
            itemBuilder: (context, index) {
              // FIX #12: Guard index out of range
              if (index >= _scanResults.length) return const SizedBox.shrink();

              final result = _scanResults[index];

              // FIX #13: result.id bisa null — gunakan fallback agar tidak crash di Set
              final resultId = result.id;
              final isSelected =
                  resultId.isNotEmpty && _selectedItems.contains(resultId);

              return Card(
                margin: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                color: isSelected ? Colors.blue[50] : null,
                child: ListTile(
                  leading: Checkbox(
                    value: isSelected,
                    activeColor: Colors.blue.shade900,
                    onChanged: resultId.isEmpty
                        ? null // FIX #14: Nonaktifkan checkbox jika id kosong
                        : (value) {
                            _safeSetState(() {
                              if (value == true) {
                                _selectedItems.add(resultId);
                              } else {
                                _selectedItems.remove(resultId);
                              }
                            });
                          },
                  ),
                  title: Text(
                    // FIX #15: scannedText bisa kosong/null
                    result.scannedText.isNotEmpty
                        ? result.scannedText
                        : '(teks kosong)',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(result.templateName ?? 'No Template'),
                      const SizedBox(height: 4),
                      // FIX #16: format() bisa throw jika scannedAt invalid
                      Text(
                        _formatDate(result.scannedAt),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    color: Colors.red,
                    onPressed: resultId.isEmpty
                        ? null // FIX #17: Nonaktifkan hapus jika id kosong
                        : () async {
                            if (!mounted) return;

                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('Konfirmasi'),
                                content: const Text('Hapus data ini?'),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: const Text('Batal'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.red,
                                      foregroundColor: Colors.white,
                                    ),
                                    child: const Text('Hapus'),
                                  ),
                                ],
                              ),
                            );

                            if (confirm == true && mounted) {
                              try {
                                await _databaseService
                                    .deleteScanResult(resultId);
                                // FIX #18: Hapus juga dari _selectedItems agar tidak stale
                                _safeSetState(
                                    () => _selectedItems.remove(resultId));
                                _showMessage('Data berhasil dihapus');
                                _loadData();
                              } catch (e) {
                                print('Error deleting item: $e');
                                _showMessage('Gagal menghapus data',
                                    isError: true);
                              }
                            }
                          },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// FIX #16 helper: format tanggal dengan aman, tidak throw exception
  String _formatDate(DateTime? date) {
    if (date == null) return '-';
    try {
      return DateFormat('dd/MM/yyyy HH:mm:ss').format(date);
    } catch (_) {
      return '-';
    }
  }
}
