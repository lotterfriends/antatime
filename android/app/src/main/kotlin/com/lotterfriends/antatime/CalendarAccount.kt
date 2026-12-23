package com.lotterfriends.antatime

import android.accounts.AbstractAccountAuthenticator
import android.accounts.Account
import android.accounts.AccountAuthenticatorResponse
import android.accounts.AccountManager
import android.app.Service
import android.content.AbstractThreadedSyncAdapter
import android.content.ContentProviderClient
import android.content.Context
import android.content.Intent
import android.content.SyncResult
import android.os.Bundle
import android.os.IBinder

/**
 * Das Konto, zu dem der Kalender „Abwesenheiten“ gehört ([AbsenceCalendar]).
 * Es hat weder Anmeldung noch Passwort und lässt sich nicht von Hand
 * hinzufügen – Android verlangt nur, dass es einen Dienst dafür gibt.
 */
class CalendarAccountService : Service() {
    private val authenticator by lazy { Authenticator(this) }

    override fun onBind(intent: Intent?): IBinder? = authenticator.iBinder

    private class Authenticator(context: Context) : AbstractAccountAuthenticator(context) {
        private fun unsupported() = Bundle().apply {
            putInt(AccountManager.KEY_ERROR_CODE, AccountManager.ERROR_CODE_UNSUPPORTED_OPERATION)
            putString(
                AccountManager.KEY_ERROR_MESSAGE,
                "Den Kalender in AnTaTime unter Einstellungen → Automatik einschalten",
            )
        }

        override fun addAccount(
            response: AccountAuthenticatorResponse?,
            accountType: String?,
            authTokenType: String?,
            requiredFeatures: Array<out String>?,
            options: Bundle?,
        ): Bundle = unsupported()

        override fun editProperties(
            response: AccountAuthenticatorResponse?,
            accountType: String?,
        ): Bundle = unsupported()

        override fun confirmCredentials(
            response: AccountAuthenticatorResponse?,
            account: Account?,
            options: Bundle?,
        ): Bundle = unsupported()

        override fun getAuthToken(
            response: AccountAuthenticatorResponse?,
            account: Account?,
            authTokenType: String?,
            options: Bundle?,
        ): Bundle = unsupported()

        override fun getAuthTokenLabel(authTokenType: String?): String? = null

        override fun updateCredentials(
            response: AccountAuthenticatorResponse?,
            account: Account?,
            authTokenType: String?,
            options: Bundle?,
        ): Bundle = unsupported()

        override fun hasFeatures(
            response: AccountAuthenticatorResponse?,
            account: Account?,
            features: Array<out String>?,
        ): Bundle = Bundle().apply { putBoolean(AccountManager.KEY_BOOLEAN_RESULT, false) }
    }
}

/**
 * Weist das Konto gegenüber Android als eines mit Kalender aus. Abzugleichen
 * gibt es nichts: [AbsenceCalendar] schreibt Änderungen selbst.
 */
class CalendarSyncService : Service() {
    private val adapter by lazy {
        object : AbstractThreadedSyncAdapter(applicationContext, false) {
            override fun onPerformSync(
                account: Account?,
                extras: Bundle?,
                authority: String?,
                provider: ContentProviderClient?,
                syncResult: SyncResult?,
            ) = Unit
        }
    }

    override fun onBind(intent: Intent?): IBinder? = adapter.syncAdapterBinder
}
