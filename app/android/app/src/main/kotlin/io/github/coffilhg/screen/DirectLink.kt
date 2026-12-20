/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)

    This program is free software: you can redistribute it and/or modify it
    under the terms of the GNU Affero General Public License as published by
    the Free Software Foundation, either version 3 of the License, or (at
    your option) any later version.

    This program is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU Affero
    General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program. If not, see https://www.gnu.org/licenses/.

    SPDX-License-Identifier: AGPL-3.0-or-later

    GitHub Repository/Branch with latest version, documentation, etc:
    https://github.com/Coffilhg/Screen
    Stars are appreciated!
*/

package io.github.coffilhg.screen

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pManager
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceInfo
import android.net.wifi.p2p.nsd.WifiP2pDnsSdServiceRequest
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.security.SecureRandom

// A direct connection between phones, without the router (record 0013).
//
// Over a home network every packet crosses the Wi-Fi twice: phone to
// router, router to phone. Wi-Fi Direct lets phones talk to each other
// straight away: the host makes its own small network (a "group") and
// viewers join it, while both usually stay on the home Wi-Fi too.
//
// - The host creates the group and advertises the room on it with Wi-Fi
//   Direct's service discovery: the room's name, its key (from which the
//   ID is computed, record 0006), its port, and the group's name and
//   passphrase, so viewers can join without a prompt on the host.
// - A viewer looks for such adverts, joins the group with that name and
//   passphrase, and then joins the room as usual at the host's address on
//   the group (always 192.168.49.1 on Android).
//
// The group is only a way through. Anyone nearby can read the advert and
// join the group, as anyone on a home network can reach a room; the room
// itself is protected as always: its key is checked and a password room
// still needs the password (records 0005, 0006).
//
// Android 10 or newer (choosing the group's name and passphrase). Needs
// the "nearby devices" permission, called location before Android 13,
// when Android also needs location turned on to find anything.
class DirectLink(private val context: Context) {
    // Calls into Dart: "directRoom" with what an advert said.
    var events: ((String, Any?) -> Unit)? = null

    private val manager =
        context.getSystemService(Context.WIFI_P2P_SERVICE) as WifiP2pManager?
    private var channel: WifiP2pManager.Channel? = null
    private val handler = Handler(Looper.getMainLooper())
    private var joining = 0 // counts join attempts, to drop stale ones

    private fun channel(): WifiP2pManager.Channel? {
        if (channel == null) {
            channel = manager?.initialize(context, Looper.getMainLooper(), null)
        }
        return channel
    }

    fun supported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && manager != null &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_DIRECT)

    /** The permission Wi-Fi Direct needs on this Android version. */
    fun permission(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.NEARBY_WIFI_DEVICES
        } else {
            Manifest.permission.ACCESS_FINE_LOCATION
        }

    fun allowed(): Boolean =
        context.checkSelfPermission(permission()) == PackageManager.PERMISSION_GRANTED

    /** Before Android 13, finding nearby phones also needs location on. */
    fun locationNeededButOff(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return false
        val location = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            !location.isLocationEnabled
        } else {
            false
        }
    }

    // ---- Host ----

    /**
     * Creates the group and advertises the room in it. [room]: short
     * keys, as in the advert ("n" name, "h" host, "k" key, "p" port, "l"
     * locked). Answers with the group's name, or an error for the host.
     */
    @SuppressLint("MissingPermission")
    fun host(room: Map<String, String>, done: (Map<String, Any?>) -> Unit) {
        val manager = manager
        val channel = channel()
        if (manager == null || channel == null || !supported()) {
            return done(failure("Wi-Fi Direct is not available on this phone."))
        }
        stopHosting {
            // Android wants "DIRECT-" and two letters or digits first.
            val network = "DIRECT-" + random(LETTERS, 2) + SUFFIX
            val passphrase = random(LETTERS, 16)
            val config = WifiP2pConfig.Builder()
                .setNetworkName(network)
                .setPassphrase(passphrase)
                .enablePersistentMode(false)
                .build()
            manager.createGroup(channel, config, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    val advert = room + mapOf("g" to network, "s" to passphrase)
                    val service = WifiP2pDnsSdServiceInfo.newInstance(NAME, TYPE, advert)
                    manager.addLocalService(channel, service, object : WifiP2pManager.ActionListener {
                        override fun onSuccess() =
                            done(mapOf("network" to network, "passphrase" to passphrase))

                        override fun onFailure(reason: Int) =
                            done(failure("The room could not be announced nearby (${reasonText(reason)})."))
                    })
                }

                override fun onFailure(reason: Int) =
                    done(failure("The direct connection could not start (${reasonText(reason)})."))
            })
        }
    }

    /**
     * Removes a group Screen made that outlived the app: when Android
     * closes an app by force, the group stays up (seen on a phone). Only
     * Screen's own groups (their names end in "-Screen") are touched.
     */
    @SuppressLint("MissingPermission")
    fun removeLeftover() {
        val manager = manager ?: return
        val channel = channel() ?: return
        if (!supported() || !allowed()) return
        try {
            manager.requestGroupInfo(channel) { group ->
                if (group != null && group.isGroupOwner &&
                    group.networkName?.endsWith(SUFFIX) == true
                ) {
                    manager.removeGroup(channel, null)
                }
            }
        } catch (error: SecurityException) {
            // Permission taken away meanwhile: nothing Screen can remove.
        }
    }

    /** Ends the group and the advert; then calls [then]. */
    fun stopHosting(then: () -> Unit = {}) {
        val manager = manager
        val channel = channel()
        if (manager == null || channel == null) return then()
        manager.clearLocalServices(channel, after {
            manager.removeGroup(channel, after(then))
        })
    }

    // ---- Viewer ----

    /** Looks for rooms advertised nearby; each turns up as "directRoom". */
    @SuppressLint("MissingPermission")
    fun discover(done: (Map<String, Any?>) -> Unit) {
        val manager = manager
        val channel = channel()
        if (manager == null || channel == null || !supported()) {
            return done(failure("Wi-Fi Direct is not available on this phone."))
        }
        manager.setDnsSdResponseListeners(
            channel,
            { _, _, _ -> },
            { domain, record, device ->
                if (domain.startsWith("$NAME.$TYPE") && record["k"] != null) {
                    events?.invoke("directRoom", record + mapOf("device" to device.deviceAddress))
                }
            },
        )
        // Looking for devices first: some phones send the room questions
        // only to devices they have already seen.
        manager.discoverPeers(channel, null)
        manager.clearServiceRequests(channel, after {
            manager.addServiceRequest(channel, WifiP2pDnsSdServiceRequest.newInstance(), after {
                manager.discoverServices(channel, object : WifiP2pManager.ActionListener {
                    override fun onSuccess() = done(emptyMap())

                    override fun onFailure(reason: Int) =
                        done(failure("Nearby phones could not be searched (${reasonText(reason)})."))
                })
            })
        })
    }

    /**
     * Joins the group [network] with [passphrase]; answers with the host's
     * address on it once connected, or an error after 30 seconds.
     */
    @SuppressLint("MissingPermission")
    fun join(network: String, passphrase: String, done: (Map<String, Any?>) -> Unit) {
        val manager = manager
        val channel = channel()
        if (manager == null || channel == null || !supported()) {
            return done(failure("Wi-Fi Direct is not available on this phone."))
        }
        val attempt = ++joining
        val config = WifiP2pConfig.Builder()
            .setNetworkName(network)
            .setPassphrase(passphrase)
            .build()
        manager.connect(channel, config, object : WifiP2pManager.ActionListener {
            override fun onSuccess() = waitForGroup(attempt, 60, done)

            override fun onFailure(reason: Int) =
                done(failure("The phone could not connect directly (${reasonText(reason)})."))
        })
    }

    // Asks every half second whether the group is up, up to [tries] times.
    private fun waitForGroup(attempt: Int, tries: Int, done: (Map<String, Any?>) -> Unit) {
        val manager = manager ?: return
        val channel = channel() ?: return
        if (attempt != joining) return // a newer attempt or a leave
        manager.requestConnectionInfo(channel) { info ->
            val owner = info?.groupOwnerAddress?.hostAddress
            when {
                info != null && info.groupFormed && !info.isGroupOwner && owner != null ->
                    done(mapOf("address" to owner))
                tries <= 0 -> {
                    leave()
                    done(failure("The direct connection did not come up in time."))
                }
                else -> handler.postDelayed({ waitForGroup(attempt, tries - 1, done) }, 500)
            }
        }
    }

    /** Leaves a group joined as a viewer. Harmless if none. */
    fun leave() {
        joining++
        val manager = manager ?: return
        val channel = channel() ?: return
        manager.cancelConnect(channel, null)
        manager.removeGroup(channel, null)
    }

    private fun failure(text: String) = mapOf("error" to text)

    // A listener that goes on either way: clearing something that is not
    // there "fails" harmlessly.
    private fun after(then: () -> Unit) = object : WifiP2pManager.ActionListener {
        override fun onSuccess() = then()
        override fun onFailure(reason: Int) = then()
    }

    private fun reasonText(reason: Int) = when (reason) {
        WifiP2pManager.BUSY -> "Wi-Fi is busy"
        WifiP2pManager.P2P_UNSUPPORTED -> "not supported"
        WifiP2pManager.NO_SERVICE_REQUESTS -> "nothing to look for"
        else -> "Wi-Fi refused"
    }

    private fun random(alphabet: String, length: Int): String {
        val random = SecureRandom()
        return (1..length).map { alphabet[random.nextInt(alphabet.length)] }.joinToString("")
    }

    companion object {
        private const val NAME = "Screen"
        private const val TYPE = "_screen._tcp"
        private const val SUFFIX = "-Screen" // ends every group name Screen makes
        private const val LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789"
    }
}
