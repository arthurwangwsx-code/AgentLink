bool fingerprintMatches(String expected, String offered) =>
    expected.isNotEmpty &&
    RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$').hasMatch(offered) &&
    expected.trim() == offered;
