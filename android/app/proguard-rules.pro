# Keep Flutter engine & plugin classes during R8 minification
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep scheduled local notification receivers
-keep class com.dexterous.flutterlocalnotifications.** { *; }

# Keep Play Core / Billing / RevenueCat reflection targets
-dontwarn com.google.android.play.core.**
-keep class com.android.billingclient.** { *; }
-keep class com.revenuecat.purchases.** { *; }
