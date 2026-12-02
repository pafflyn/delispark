import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../models/reservasi.dart';
import '../providers/reservasi_provider.dart';
import '../widgets/format.dart';
import 'pembayaran_sukses_screen.dart';

class PembayaranScreen extends StatefulWidget {
  final Reservasi reservasi;

  const PembayaranScreen({super.key, required this.reservasi});

  @override
  State<PembayaranScreen> createState() => _PembayaranScreenState();
}

class _PembayaranScreenState extends State<PembayaranScreen> {
  String _metode = 'QRIS';
  bool _memproses = false;
  bool _memprosesKedaluwarsa = false;
  int _sisaDetik = 0;
  String? _errorKedaluwarsa;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sisaDetik = widget.reservasi.sisaPembayaranDetik;
    if (_sisaDetik <= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tandaiKedaluwarsa());
    } else {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_sisaDetik <= 1) {
          _timer?.cancel();
          setState(() => _sisaDetik = 0);
          _tandaiKedaluwarsa();
        } else {
          setState(() => _sisaDetik -= 1);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _waktuTersisa {
    final menit = (_sisaDetik ~/ 60).toString().padLeft(2, '0');
    final detik = (_sisaDetik % 60).toString().padLeft(2, '0');
    return '$menit:$detik';
  }

  Future<void> _tandaiKedaluwarsa() async {
    if (_memprosesKedaluwarsa) return;
    setState(() {
      _memprosesKedaluwarsa = true;
      _errorKedaluwarsa = null;
    });
    try {
      await context.read<ReservasiProvider>().expire(widget.reservasi.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _errorKedaluwarsa = e.toString());
    } finally {
      if (mounted) setState(() => _memprosesKedaluwarsa = false);
    }
  }

  Future<void> _bayar() async {
    if (_sisaDetik <= 0 || !widget.reservasi.sedangMenunggu) return;
    final reservasi = widget.reservasi;
    setState(() => _memproses = true);
    try {
      await context.read<ReservasiProvider>().bayar(
        idReservasi: reservasi.id,
        jumlahBayar: reservasi.totalHarga.round(),
        metode: _metode,
      );
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => PembayaranSuksesScreen(idReservasi: reservasi.id),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _memproses = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reservasi = widget.reservasi;

    return Scaffold(
      appBar: AppBar(title: const Text('Pembayaran')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reservasi.namaWahana,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(reservasi.namaSesi),
                  if (reservasi.waktuMulai.isNotEmpty)
                    Text(formatTanggalPanjang(reservasi.waktuMulai)),
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total bayar'),
                      Text(
                        formatRupiah(reservasi.totalHarga),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: _sisaDetik > 0
                ? const Color(0xFFFFFAEB)
                : const Color(0xFFFEF3F2),
            child: ListTile(
              leading: Icon(
                _sisaDetik > 0
                    ? Icons.timer_outlined
                    : Icons.timer_off_outlined,
                color: _sisaDetik > 0
                    ? const Color(0xFFB54708)
                    : const Color(0xFFB42318),
              ),
              title: Text(
                _sisaDetik > 0
                    ? 'Selesaikan pembayaran dalam'
                    : 'Waktu pembayaran habis',
              ),
              subtitle: Text(
                _errorKedaluwarsa ??
                    (_sisaDetik > 0
                        ? _waktuTersisa
                        : _memprosesKedaluwarsa
                        ? 'Memperbarui status reservasi...'
                        : 'Reservasi akan gagal dan kuota dikembalikan.'),
                style: TextStyle(
                  color: _sisaDetik > 0
                      ? const Color(0xFFB54708)
                      : const Color(0xFFB42318),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (_sisaDetik == 0 && _errorKedaluwarsa != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _memprosesKedaluwarsa ? null : _tandaiKedaluwarsa,
              child: const Text('Coba perbarui status'),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Metode Pembayaran',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Card(
            child: RadioGroup<String>(
              groupValue: _metode,
              onChanged: (v) => setState(() => _metode = v ?? _metode),
              child: const Column(
                children: [
                  RadioListTile<String>(
                    value: 'QRIS',
                    title: Text('QRIS'),
                    subtitle: Text('Scan kode QR di loket pembayaran'),
                    secondary: Icon(Icons.qr_code_2),
                  ),
                  Divider(height: 1),
                  RadioListTile<String>(
                    value: 'BANK',
                    title: Text('Transfer Bank'),
                    subtitle: Text('Transfer ke rekening Delis Park'),
                    secondary: Icon(Icons.account_balance_outlined),
                  ),
                ],
              ),
            ),
          ),
          if (_metode == 'QRIS') ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Scan QRIS Merchant',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Periksa nama merchant dan masukkan nominal sesuai total bayar.',
                    ),
                    const SizedBox(height: 12),
                    Image.network(
                      ApiConfig.url('/static/uploads/QRIS.jpeg'),
                      height: 360,
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return const SizedBox(
                          height: 240,
                          child: Center(child: CircularProgressIndicator()),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox(
                            height: 120,
                            child: Center(
                              child: Text(
                                'QRIS gagal dimuat. Periksa koneksi ke server.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _memproses || _sisaDetik <= 0 ? null : _bayar,
            icon: _memproses
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.payment),
            label: Text(
              _memproses
                  ? 'Memproses...'
                  : _sisaDetik <= 0
                  ? 'Waktu pembayaran habis'
                  : 'Bayar ${formatRupiah(reservasi.totalHarga)}',
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Pembayaran pada aplikasi ini bersifat simulasi (tanpa payment gateway), sama seperti versi web.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
