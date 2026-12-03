# Extend the official runners; keep the released IaCStack CLI and engine versions.
FROM ghcr.io/iacstack/iacstack-runner-opentofu:v0.1.0-alpha.2 AS opentofu
FROM registry.k8s.io/kubectl:v1.35.0 AS kubectl
FROM docker.io/amazon/aws-cli:2.27.41 AS awscli

FROM ghcr.io/iacstack/iacstack-runner-terraform:v0.1.0-alpha.2
USER root
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-yaml \
    && rm -rf /var/lib/apt/lists/*
COPY --from=opentofu /usr/local/bin/tofu /usr/local/bin/tofu
COPY --from=opentofu /usr/share/licenses/iacstack/LICENSES/ /usr/share/licenses/iacstack/LICENSES/
COPY --from=kubectl /bin/kubectl /usr/local/bin/kubectl
COPY --from=awscli /usr/local/aws-cli /usr/local/aws-cli
RUN ln -s /usr/local/aws-cli/v2/current/bin/aws /usr/local/bin/aws
ENV AWS_EC2_METADATA_DISABLED=true
USER 10001:10001
