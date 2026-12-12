// SPDX-License-Identifier: Apache-2.0
package app.orbito.gsfreader;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.Binder;

/** Only the guest shell can request this one value. No network or persistent storage. */
public final class GsfReader extends ContentProvider {
    private static final Uri REQUEST = Uri.parse("content://app.orbito.gsfreader/id");
    private static final Uri GSERVICES = Uri.parse("content://com.google.android.gsf.gservices");

    @Override public boolean onCreate() { return true; }

    @Override public Cursor query(Uri uri, String[] projection, String selection,
                                  String[] args, String order) {
        if (Binder.getCallingUid() != 2000 || !REQUEST.equals(uri)) throw new SecurityException();
        long identity = Binder.clearCallingIdentity();
        try {
            return response(readId());
        } catch (SecurityException denied) {
            return response("denied");
        } catch (RuntimeException unavailable) {
            return response("unavailable");
        } finally {
            Binder.restoreCallingIdentity(identity);
        }
    }

    private String readId() {
        try (Cursor row = getContext().getContentResolver().query(
                GSERVICES, null, null, new String[]{"android_id"}, null)) {
            if (row == null) return "unavailable";
            if (row.getColumnCount() < 2 || !row.moveToFirst() ||
                    !"android_id".equals(row.getString(0)) || row.isNull(1)) return "pending";
            String value = row.getString(1);
            if (!value.matches("-?[0-9]{1,20}")) return "invalid";
            try {
                long bits = value.startsWith("-") ? Long.parseLong(value) : Long.parseUnsignedLong(value);
                if (bits == 0 || bits == -1) return "pending";
                return Long.toUnsignedString(bits);
            } catch (NumberFormatException invalid) {
                return "invalid";
            }
        }
    }

    private Cursor response(String value) {
        MatrixCursor cursor = new MatrixCursor(new String[]{"orbito_gsf"}, 1);
        cursor.addRow(new Object[]{value});
        return cursor;
    }

    @Override public String getType(Uri uri) { return null; }
    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues values, String where, String[] args) {
        throw new UnsupportedOperationException();
    }
    @Override public int delete(Uri uri, String where, String[] args) { throw new UnsupportedOperationException(); }
}
