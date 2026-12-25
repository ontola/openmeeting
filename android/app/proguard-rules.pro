# flutter_secure_storage refers to Tink's Android keyset manager, which is only
# needed for its old EncryptedSharedPreferences path and is not on the
# classpath. Without this R8 stops the release build on the missing classes.
-dontwarn com.google.crypto.tink.**
-dontwarn com.google.errorprone.annotations.**
