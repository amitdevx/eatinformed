package com.eatinformed.app

import android.app.Activity
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetGoogleIdOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

object AuthBridge {
    const val CHANNEL = "com.eatinformed.app/auth"

    fun attach(activity: Activity, channel: MethodChannel) {
        val credentialManager = CredentialManager.create(activity)
        val scope = CoroutineScope(Dispatchers.Main)

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "signInWithGoogle" -> {
                    val serverClientId = call.argument<String>("serverClientId")
                    val nonce = call.argument<String>("nonce")
                    val filterAuthorized = call.argument<Boolean>("filterAuthorized") ?: true

                    if (serverClientId.isNullOrBlank()) {
                        result.error("invalid_argument", "serverClientId is required", null)
                        return@setMethodCallHandler
                    }

                    scope.launch {
                        try {
                            val googleIdOption = GetGoogleIdOption.Builder()
                                .setFilterByAuthorizedAccounts(filterAuthorized)
                                .setServerClientId(serverClientId)
                                .setAutoSelectEnabled(filterAuthorized)
                                .apply {
                                    if (!nonce.isNullOrBlank()) {
                                        setNonce(nonce)
                                    }
                                }
                                .build()

                            val request = GetCredentialRequest.Builder()
                                .addCredentialOption(googleIdOption)
                                .build()

                            val response = credentialManager.getCredential(
                                request = request,
                                context = activity
                            )

                            val credential = response.credential
                            if (credential is CustomCredential && credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                                val googleIdTokenCredential = GoogleIdTokenCredential.createFrom(credential.data)
                                result.success(
                                    mapOf(
                                        "idToken" to googleIdTokenCredential.idToken,
                                        "id" to googleIdTokenCredential.id,
                                        "displayName" to googleIdTokenCredential.displayName,
                                        "givenName" to googleIdTokenCredential.givenName,
                                        "familyName" to googleIdTokenCredential.familyName,
                                        "profilePictureUri" to googleIdTokenCredential.profilePictureUri?.toString()
                                    )
                                )
                            } else {
                                result.error("unsupported_credential", "Unsupported credential type", null)
                            }
                        } catch (e: NoCredentialException) {
                            result.error("no_credentials", e.message ?: "No saved credentials found", null)
                        } catch (e: GetCredentialCancellationException) {
                            result.error("canceled", "User canceled sign-in", null)
                        } catch (e: Exception) {
                            result.error("auth_failed", e.message ?: "Authentication failed", null)
                        }
                    }
                }
                "signOut" -> {
                    scope.launch {
                        try {
                            credentialManager.clearCredentialState(ClearCredentialStateRequest())
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("sign_out_failed", e.message ?: "Sign out failed", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
