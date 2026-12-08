# Stage 1 ("build"): turn the React code into plain HTML, CSS and JavaScript files.
# Pinned Node.js LTS image. Node and npm are needed only for building, so this stage is not shipped.
FROM node:26.13.1-alpine AS build
# Work inside /app so all paths below are relative to one folder.
WORKDIR /app
# Copy only the dependency files first, so Docker reuses the install layer when only our code changes.
COPY package.json package-lock.json ./
# Install exact versions from the lock file; `npm ci` fails if the lock file and package.json disagree.
# The cache mount keeps downloads between builds and is not part of the image.
RUN --mount=type=cache,target=/root/.npm npm ci
# Copy the rest of the code.
COPY . .
# Check the types and write the finished site to /app/dist.
RUN npm run build

# Stage 2: the image we ship: the nginx web server (official "unprivileged" variant) and our files.
FROM nginxinc/nginx-unprivileged:1.30.6-alpine
# Become root for the next line only: installing packages needs it.
USER root
# Ports below 1024 are normally for root only. This gives the nginx program, and nothing else, the
# right to open port 80. The tool that does it (libcap) is removed again in the same layer.
RUN apk add --no-cache --virtual .setcap libcap && setcap cap_net_bind_service=+ep /usr/sbin/nginx && apk del .setcap
# Replace the default site with ours.
COPY nginx.conf /etc/nginx/conf.d/default.conf
# Copy the finished site from stage 1. Node, npm and the source code stay behind.
COPY --from=build /app/dist /usr/share/nginx/html
# Run as the unprivileged nginx user (101) from here on.
USER 101
# Documentation only: nginx listens on 80. The ALB target group and sg-frontend use this port.
EXPOSE 80
# Docker asks nginx every 30 s if it is alive. (ECS ignores this line; the load balancer checks /healthz.)
HEALTHCHECK --interval=30s --timeout=3s --retries=3 CMD ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1/healthz"]
