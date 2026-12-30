package bank;

import org.springframework.context.annotation.*;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.method.configuration.EnableMethodSecurity;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;

/** The guard at the door. Our own chain replaces Spring Boot's, so the Actuator pages need rules here too. */
@Configuration @EnableMethodSecurity
class SecurityConfig {
    @Bean SecurityFilterChain guard(HttpSecurity http) throws Exception {
        return http.authorizeHttpRequests(a -> a
                        .requestMatchers("/actuator/health/**").permitAll()
                        .requestMatchers("/actuator/**").hasAuthority("SCOPE_admin")
                        .requestMatchers(HttpMethod.POST, "/transfers").hasAuthority("SCOPE_transfer")
                        .anyRequest().authenticated())
                .oauth2ResourceServer(o -> o.jwt(Customizer.withDefaults()))
                .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
                .csrf(c -> c.disable())                  // safe here only because the pass travels in a header, never in a cookie
                .build();
    }
}
