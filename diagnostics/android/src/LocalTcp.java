package com.chenyifan.harmonyplay.probe;

import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;

final class LocalTcp {
    private LocalTcp() {}

    static boolean roundTrip() throws IOException {
        InetAddress self = InetAddress.getLoopbackAddress();
        try (ServerSocket listener = new ServerSocket(0, 1, self);
             Socket client = new Socket()) {
            listener.setSoTimeout(1200);
            client.setSoTimeout(1200);
            client.connect(new InetSocketAddress(self, listener.getLocalPort()), 1200);
            try (Socket accepted = listener.accept()) {
                accepted.setSoTimeout(1200);
                if (!accepted.getInetAddress().isLoopbackAddress()
                        || accepted.getPort() != client.getLocalPort()) return false;
                client.getOutputStream().write(0x45);
                if (accepted.getInputStream().read() != 0x45) return false;
                accepted.getOutputStream().write(0x72);
                return client.getInputStream().read() == 0x72;
            }
        }
    }
}
