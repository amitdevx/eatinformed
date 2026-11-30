package com.eatinformed.app

import android.app.Activity
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialCustomException
import androidx.credentials.exceptions.GetCredentialProviderConfigurationException
import androidx.credentials.exceptions.GetCredentialUnsupportedException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetGoogleIdOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicBoolean

object AuthBridge {
    const val CHANNEL = "com.eatinformed.app/auth"
    private val isAuthenticating = AtomicBoolean(false)
    private var scope: CoroutineScope? = null
    private var attachedChannel: MethodChannel? = null

    fun attach(activity: Activity, channel: MethodChannel) {
        val credentialManager = CredentialManager.create(activity)
        scope?.cancel()
        scope = CoroutineScope(Dispatchers.Main + SupervisorJob())
        attachedChannel = channel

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

                    if (!isAuthenticating.compareAndSet(false, true)) {
                        result.error("concurrent_request", "Authentication is already in progress", null)
                        return@setMethodCallHandler
                    }

                    scope?.launch {
                        try {
                            val request = if (filterAuthorized) {
                                val option = GetGoogleIdOption.Builder()
                                    .setFilterByAuthorizedAccounts(true)
                                    .setServerClientId(serverClientId)
                                    .setAutoSelectEnabled(true)
                                    .apply {
                                        if (!nonce.isNullOrBlank()) {
                                            setNonce(nonce)
                                        }
                                    }
                                    .build()
                                GetCredentialRequest.Builder()
                                    .addCredentialOption(option)
                                    .build()
                            } else {
                                val googleIdOption = GetGoogleIdOption.Builder()
                                    .setFilterByAuthorizedAccounts(false)
                                    .setServerClientId(serverClientId)
                                    .setAutoSelectEnabled(false)
                                    .apply {
                                        if (!nonce.isNullOrBlank()) {
                                            setNonce(nonce)
                                        }
                                    }
                                    .build()
                                GetCredentialRequest.Builder()
                                    .addCredentialOption(googleIdOption)
                                    .build()
                            }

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
                                result.error("unsupported_credential", "Unsupported credential type returned", null)
                            }
                        } catch (e: NoCredentialException) {
                            result.error("no_credentials", "No saved credentials found", null)
                        } catch (e: GetCredentialCancellationException) {
                            result.error("canceled", "User canceled sign-in", null)
                        } catch (e: GetCredentialProviderConfigurationException) {
                            result.error("configuration_error", "Provider configuration error: ${e.message}", null)
                        } catch (e: GetCredentialUnsupportedException) {
                            result.error("unsupported", "Credential Manager unsupported on this device", null)
                        } catch (e: Exception) {
                            val msg = e.message ?: "Unknown error"
                            if (msg.contains("10:") || msg.contains("16:") || msg.contains("DEVELOPER_ERROR") || msg.contains("API_NOT_CONNECTED")) {
                                result.error("configuration_error", "Google Play Services configuration error (10/16/DEVELOPER_ERROR). Verify SHA-1 and package identity.", null)
                            } else if (msg.contains("7:") || msg.contains("NETWORK_ERROR")) {
                                result.error("network_error", "Network error communicating with Google Play Services", null)
                            } else {
                                result.error("auth_failed", "Authentication failed: $msg", null)
                            }
                        } finally {
                            isAuthenticating.set(false)
                        }
                    }
                }
                "signOut" -> {
                    val authScope = scope
                    if (authScope == null) {
                        result.error("bridge_detached", "Authentication bridge is unavailable", null)
                        return@setMethodCallHandler
                    }
                    authScope.launch {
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

    fun detach() {
        attachedChannel?.setMethodCallHandler(null)
        attachedChannel = null
        scope?.cancel()
        scope = null
        isAuthenticating.set(false)
    }
}
