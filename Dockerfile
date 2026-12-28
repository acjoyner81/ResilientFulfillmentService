# Multi-stage Dockerfile for Resilient Fulfillment Microservice

# Stage 1: Build JAR using Maven
FROM maven:3.9.6-eclipse-temurin-17 AS builder
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn clean package -DskipTests

# Stage 2: Minimal Linux Runtime Image
FROM eclipse-temurin:17-jre
WORKDIR /opt/fulfillment-service

# OpenShift restricted-SCC compatible identity:
# - Runs as UID 1001, but OpenShift assigns a random UID from the namespace
#   range whose primary group is 0 (root group). Ownership by group 0 with
#   group-write (chmod g=u) therefore works under both a fixed UID locally
#   and an arbitrary UID on OpenShift. A dedicated system user/group with a
#   fixed low UID breaks there: its dirs are unwritable by the random UID.
RUN useradd --uid 1001 --gid 0 --no-create-home appuser

# Copy built artifact from builder stage
COPY --from=builder --chown=1001:0 /app/target/resilient-fulfillment-service-1.0.0-SNAPSHOT.jar app.jar

# App + log directories writable by group 0 (see above). The logback FILE
# appender writes to ${logging.file.path}/resilient-fulfillment.log
# (compose/k8s set LOGGING_FILE_PATH=/opt/fulfillment-service/logs).
RUN mkdir -p /opt/fulfillment-service/logs /var/log/fulfillment-service \
    && chown -R 1001:0 /opt/fulfillment-service /var/log/fulfillment-service \
    && chmod -R g=u /opt/fulfillment-service /var/log/fulfillment-service

USER 1001

EXPOSE 8080

# Size the heap from the container memory limit instead of fixed -Xmx, so the
# same image behaves under any `resources.limits.memory` on OpenShift/k8s.
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-XX:+UseG1GC", "-jar", "app.jar"]
