# Build stage
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /workspace

COPY .mvn .mvn
COPY mvnw pom.xml ./
RUN chmod +x mvnw
RUN ./mvnw -B dependency:go-offline

COPY src ./src
RUN ./mvnw -B clean package -DskipTests

# Minimal, non-root runtime stage
FROM gcr.io/distroless/java21-debian13:nonroot
WORKDIR /app

COPY --chown=65532:65532 --from=build /workspace/target/account-service-0.0.1-SNAPSHOT.jar /app/app.jar

# Preserve the JVM container-memory setting used by the previous runtime image.
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75.0"

EXPOSE 8080
CMD ["/app/app.jar"]
