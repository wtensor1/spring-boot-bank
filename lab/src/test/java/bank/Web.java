package bank;

import com.nimbusds.jose.*;
import com.nimbusds.jose.crypto.RSASSASigner;
import com.nimbusds.jwt.*;
import java.net.URI;
import java.net.http.*;
import java.nio.file.*;
import java.security.*;
import java.time.Instant;
import java.util.*;
import java.util.function.UnaryOperator;

/** Test helper: the pass office (signs passes with a key made for this run) and a small web client. */
final class Web {
    static final KeyPair KEY = newKey();
    static final String PUBLIC_KEY = writePublicKey();

    static KeyPair newKey() {
        try { var g = KeyPairGenerator.getInstance("RSA"); g.initialize(2048); return g.generateKeyPair(); } catch (GeneralSecurityException e) { throw new IllegalStateException(e); }
    }

    /** The app only ever gets the public half. */
    private static String writePublicKey() {
        try {
            var file = Files.createTempFile("bank-public", ".pem");
            Files.writeString(file, "-----BEGIN PUBLIC KEY-----\n" + Base64.getMimeEncoder().encodeToString(KEY.getPublic().getEncoded()) + "\n-----END PUBLIC KEY-----\n");
            return "file:" + file;
        } catch (java.io.IOException e) { throw new java.io.UncheckedIOException(e); }
    }

    static String pass(String user, String scopes) { return pass(user, scopes, KEY, c -> c); }

    /** A signed pass (JWT); change lets a test spoil one field. */
    static String pass(String user, String scopes, KeyPair key, UnaryOperator<JWTClaimsSet.Builder> change) {
        try {
            var claims = change.apply(new JWTClaimsSet.Builder().subject(user).audience("bank").claim("scope", scopes).issueTime(new Date()).expirationTime(Date.from(Instant.now().plusSeconds(300)))).build();
            var jwt = new SignedJWT(new JWSHeader(JWSAlgorithm.RS256), claims);
            jwt.sign(new RSASSASigner(key.getPrivate()));
            return jwt.serialize();
        } catch (JOSEException e) { throw new IllegalStateException(e); }
    }

    static HttpResponse<String> call(int port, String method, String path, String pass, String json) {
        var r = HttpRequest.newBuilder(URI.create("http://localhost:" + port + path)).header("Content-Type", "application/json")
                .method(method, json == null ? HttpRequest.BodyPublishers.noBody() : HttpRequest.BodyPublishers.ofString(json));
        if (pass != null) r.header("Authorization", "Bearer " + pass);
        try (var client = HttpClient.newHttpClient()) { return client.send(r.build(), HttpResponse.BodyHandlers.ofString()); } catch (Exception e) { throw new IllegalStateException(e); }
    }
}
