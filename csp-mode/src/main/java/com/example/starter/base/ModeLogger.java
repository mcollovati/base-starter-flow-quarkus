package com.example.starter.base;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.enterprise.event.Observes;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import com.vaadin.flow.function.DeploymentConfiguration;
import com.vaadin.flow.server.ServiceInitEvent;

/**
 * Logs the Content Security Policy mode that the application runs with, and
 * where it comes from, when the Vaadin service starts (vaadin/flow#28172,
 * #28173). scripts/cases.sh reads the line:
 *
 * <pre>
 * CSP-MODE mode=strict production=true build=strict override=none
 * </pre>
 *
 * The property names are written out, so that the class compiles with Vaadin
 * 25.4 too.
 */
@ApplicationScoped
public class ModeLogger {

    private static final Logger LOGGER = LoggerFactory
            .getLogger(ModeLogger.class);
    private static final String BUILD_INFO = "META-INF/VAADIN/config/flow-build-info.json";
    private static final Pattern BUILD_CSP = Pattern
            .compile("\"contentSecurityPolicy\"\\s*:\\s*\"([^\"]*)\"");

    void log(@Observes ServiceInitEvent event) {
        DeploymentConfiguration configuration = event.getSource()
                .getDeploymentConfiguration();
        LOGGER.info("CSP-MODE mode={} production={} build={} override={}",
                configuration.getContentSecurityPolicyMode().name()
                        .toLowerCase(),
                configuration.isProductionMode(), buildValue(),
                configuration.getStringProperty(
                        "contentSecurityPolicyOverride", "none"));
    }

    private static String buildValue() {
        try (InputStream in = Thread.currentThread().getContextClassLoader()
                .getResourceAsStream(BUILD_INFO)) {
            if (in == null) {
                return "no-build-info";
            }
            Matcher matcher = BUILD_CSP.matcher(
                    new String(in.readAllBytes(), StandardCharsets.UTF_8));
            return matcher.find() ? matcher.group(1) : "none";
        } catch (IOException e) {
            return "unreadable";
        }
    }
}
