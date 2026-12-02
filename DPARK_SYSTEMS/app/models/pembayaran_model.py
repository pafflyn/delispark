from app import mysql
from app.models.reservasi_model import expire_overdue_reservations
from app.utils.tiket_pdf import generate_ticket_pdf
from app.utils.send_email import send_email
from app.utils.qr_generator import generate_qr_buffer


class PaymentExpiredError(ValueError):
    """Raised when a reservation can no longer be paid."""


def add_pembayaran(id_reservasi, form):
    """Create a pembayaran record, update reservasi status, generate PDF tickets.
    Does NOT auto-send email. Returns a dict with keys: id_pembayaran, pdf_file, email_to, nama_user.
    """
    pdf_file = None

    # Safely cast jumlah_bayar to int
    try:
        jumlah = int(form['jumlah_bayar'])
    except (ValueError, TypeError):
        raise ValueError(f"Invalid jumlah_bayar value: {form['jumlah_bayar']}")

    metode = form['metode_pembayaran']

    expire_overdue_reservations(id_reservasi=id_reservasi)
    cur = mysql.connection.cursor()

    try:
        cur.execute(
            """SELECT status_pembayaran
               FROM reservasi
               WHERE id_reservasi = %s
               FOR UPDATE""",
            (id_reservasi,),
        )
        reservation = cur.fetchone()
        if not reservation:
            raise ValueError('Reservasi tidak ditemukan.')
        if reservation[0] == 'gagal':
            raise PaymentExpiredError('Waktu pembayaran telah habis. Reservasi gagal.')
        if reservation[0] != 'menunggu':
            raise ValueError('Reservasi ini tidak sedang menunggu pembayaran.')

        cur.execute(
            """UPDATE reservasi
               SET status_pembayaran = 'selesai'
               WHERE id_reservasi = %s
                 AND status_pembayaran = 'menunggu'
                 AND tanggal_reservasi > DATE_SUB(NOW(), INTERVAL 10 MINUTE)""",
            (id_reservasi,),
        )
        if cur.rowcount != 1:
            mysql.connection.rollback()
            expire_overdue_reservations(id_reservasi=id_reservasi)
            raise PaymentExpiredError('Waktu pembayaran telah habis. Reservasi gagal.')

        cur.execute("""
            INSERT INTO pembayaran (id_reservasi, jumlah_bayar, metode_pembayaran)
            VALUES (%s, %s, %s)
        """, (id_reservasi, jumlah, metode))
        id_pembayaran = cur.lastrowid

        cur.execute("""
            SELECT t.kode_tiket, t.status_tiket, w.nama_wahana, s.nama_sesi, u.email, u.nama_pengguna
            FROM tiket t
            JOIN sesi s ON t.id_sesi = s.id_sesi
            JOIN wahana w ON s.id_wahana = w.id_wahana
            JOIN reservasi r ON t.id_reservasi = r.id_reservasi
            JOIN pengguna u ON r.id_pengguna = u.id_pengguna
            WHERE r.id_reservasi = %s
        """, (id_reservasi,))
        tiket_raw = cur.fetchall()

        tiket_list = []
        for row in tiket_raw:
            tiket_list.append({
                "kode_tiket": row[0],
                "status_tiket": row[1],
                "nama_wahana": row[2],
                "nama_sesi": row[3],
                "qr_buf": generate_qr_buffer(row[0]),
                "email": row[4],
                "nama_user": row[5]
            })

        email_to = nama_user = None
        filepath = None
        if tiket_list:
            email_to = tiket_list[0]["email"]
            nama_user = tiket_list[0]["nama_user"]
            filepath, public_url = generate_ticket_pdf(tiket_list, id_reservasi, nama_user)
            pdf_file = public_url

        mysql.connection.commit()
    except Exception:
        mysql.connection.rollback()
        raise
    finally:
        cur.close()

    return {
        'id_pembayaran': id_pembayaran,
        'pdf_file': pdf_file,
        'pdf_filepath': filepath if tiket_list else None,
        'email_to': email_to,
        'nama_user': nama_user
    }
