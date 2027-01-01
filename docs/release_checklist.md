- [ ] Replace the temporary support email in `lib/config/app_config.dart`
      (`AppConfig.supportEmail`) with the dedicated Ora Forma support address
      before the first store release. Then re-test Help & Support > Email support.
- [ ] Replace the placeholder app ID (`com.example.catholic_habits` on Android,
      `com.example.catholicHabits` on iPhone) and register the new ID in
      Firebase. It cannot be changed after the first store release.
- [ ] Switch the daily verses in `lib/utils/daily_verses.dart` to the Catholic
      American Bible (due February 10, 2027) once the Confraternity of Christian
      Doctrine grants a digital license. Include the copyright notice it
      requires. Until then, use only public domain wording. See
      https://www.usccb.org/offices/new-american-bible/permissions
- [ ] Create an Android upload key and use it to sign release builds. They are
      currently signed with the debug key, which Google Play rejects.
- [ ] Publish a privacy policy and a web page for requesting account deletion,
      and link the privacy policy in the app. Both stores require the policy,
      and Google Play requires the deletion page.
