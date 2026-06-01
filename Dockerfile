# Stage 1: Build the frontend and email builder
FROM node:20-alpine AS frontend

WORKDIR /app

# Copy frontend dependencies
COPY frontend/package.json frontend/yarn.lock ./frontend/
COPY frontend/email-builder/package.json frontend/email-builder/yarn.lock* ./frontend/email-builder/

# Install frontend dependencies
RUN cd frontend && yarn install --frozen-lockfile
RUN cd frontend/email-builder && yarn install --frozen-lockfile

# Copy frontend source
COPY frontend/ ./frontend/

# Build email builder and copy to frontend public
RUN cd frontend/email-builder && yarn build
RUN mkdir -p frontend/public/static/email-builder && cp -r frontend/email-builder/dist/* frontend/public/static/email-builder/

# Build frontend
RUN cd frontend && yarn build

# Stage 2: Build the Go binary and bundle with stuffbin
FROM golang:1.26-alpine AS builder

RUN apk --no-cache add git make

WORKDIR /app

# Copy Go module files and download dependencies
COPY go.mod go.sum ./
RUN go mod download

# Copy source code
COPY . .

# Copy built frontend from stage 1
COPY --from=frontend /app/frontend/dist ./frontend/dist
COPY --from=frontend /app/frontend/public/static/email-builder ./frontend/public/static/email-builder

# Install stuffbin
RUN go install github.com/knadh/stuffbin/...

# Build the Go binary
RUN CGO_ENABLED=0 go build -o listmonk -ldflags="-s -w" ./cmd

# Bundle static assets into the binary
RUN stuffbin -a stuff -in listmonk -out listmonk \
    config.toml.sample \
    schema.sql \
    queries:/queries \
    permissions.json \
    static/public:/public \
    static/email-templates \
    frontend/dist:/admin \
    i18n:/i18n

# Stage 3: Final runtime image
FROM alpine:latest

RUN apk --no-cache add ca-certificates tzdata shadow su-exec

WORKDIR /listmonk

COPY --from=builder /app/listmonk .
COPY config.toml.sample config.toml
COPY docker-entrypoint.sh /usr/local/bin/

RUN chmod +x /usr/local/bin/docker-entrypoint.sh

EXPOSE 9000

ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["./listmonk"]
