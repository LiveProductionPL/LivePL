'use strict';

// Potwierdzenie właściciela przed skopiowaniem zapisanego hasła: Windows Hello (PIN, odcisk palca, twarz)
// albo Touch ID na Macu. Linux: brak, przełącznik w ustawieniach jest wtedy niedostępny.
// Windows: UserConsentVerifier z WinRT przez PowerShell (jawny skrypt, src/powershell.js), bez dodatkowych bibliotek.

const { systemPreferences } = require('electron');
const { powershell } = require('./powershell');

const POCZATEK = "Add-Type -AssemblyName System.Runtime.WindowsRuntime;"
  + "$m = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.IsGenericMethod"
  + " -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1;"
  + "$null = [Windows.Security.Credentials.UI.UserConsentVerifier,Windows.Security.Credentials.UI,ContentType=WindowsRuntime];";

let dostepnosc = null; // obietnica: true/false, sprawdzane raz na uruchomienie

function dostepna() {
  if (dostepnosc) return dostepnosc;
  if (process.platform === 'darwin') {
    dostepnosc = Promise.resolve(!!(systemPreferences.canPromptTouchID && systemPreferences.canPromptTouchID()));
  } else if (process.platform === 'win32') {
    dostepnosc = powershell(POCZATEK
      + "$op = [Windows.Security.Credentials.UI.UserConsentVerifier]::CheckAvailabilityAsync();"
      + "$t = $m.MakeGenericMethod([Windows.Security.Credentials.UI.UserConsentVerifierAvailability]).Invoke($null, @($op));"
      + "[Console]::Out.Write([string]$t.Result)", {}, 30000)
      .then(w => w === 'Available')
      .catch(() => false);
  } else {
    dostepnosc = Promise.resolve(false);
  }
  return dostepnosc;
}

// true: właściciel potwierdził; false: anulował albo nie wyszło
async function potwierdz(powod) {
  if (process.platform === 'darwin') {
    try { await systemPreferences.promptTouchID(powod); return true; } catch { return false; }
  }
  if (process.platform !== 'win32') return false;
  try {
    const w = await powershell(POCZATEK
      + "$op = [Windows.Security.Credentials.UI.UserConsentVerifier]::RequestVerificationAsync($env:LIVEPL_POWOD);"
      + "$t = $m.MakeGenericMethod([Windows.Security.Credentials.UI.UserConsentVerificationResult]).Invoke($null, @($op));"
      + "[Console]::Out.Write([string]$t.Result)", { LIVEPL_POWOD: String(powod).slice(0, 200) }, 120000);
    return w === 'Verified';
  } catch {
    return false;
  }
}

module.exports = { dostepna, potwierdz };
