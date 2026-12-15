package policy_modules.observability

import rego.v1

import data.policy_modules.common

context := json.unmarshal(input.context)
bucket_name(component) := sprintf("%s-%s-%s-observability-%s", [context.variables.entity, context.variables.environment, context.target.accountId, component])
bucket_arn(bucket) := sprintf("arn:aws:s3:::%s", [bucket])
amp_alias := sprintf("%s-%s-observability", [context.variables.entity, context.variables.environment])

addresses := {
	"aws_s3_bucket.this": "aws_s3_bucket",
	"aws_s3_bucket_public_access_block.this": "aws_s3_bucket_public_access_block",
	"aws_s3_bucket_ownership_controls.this": "aws_s3_bucket_ownership_controls",
	"aws_s3_bucket_server_side_encryption_configuration.this": "aws_s3_bucket_server_side_encryption_configuration",
	"aws_s3_bucket_policy.tls_only": "aws_s3_bucket_policy",
}

managed(c, component) if {
	c.mode == "managed"
	some suffix
	c.type == addresses[suffix]
	c.address == sprintf("module.telemetry_storage[%s].%s", [json.marshal(component), suffix])
}

allowed(c) if {
	c.mode == "data"
	c.type == "aws_partition"
	c.change.actions == ["read"]
	c.address == "data.aws_partition.current"
}

allowed(c) if {
	c.mode == "data"
	c.type == "aws_partition"
	c.change.actions == ["read"]
	some component in {"loki", "tempo"}
	c.address == sprintf("module.telemetry_storage[%s].data.aws_partition.current", [json.marshal(component)])
}

allowed(c) if {
	some component in {"loki", "tempo"}
	managed(c, component)
	common.deletes(c)
	c.change.before.bucket == bucket_name(component)
}

allowed(c) if {
	some component in {"loki", "tempo"}
	managed(c, component)
	common.creates_or_updates(c)
	c.change.after.bucket == bucket_name(component)
	safe(c.type, c.change.after)
}

amp(c) if {
	c.mode == "managed"
	c.type == "aws_prometheus_workspace"
	c.address == "aws_prometheus_workspace.this"
}

allowed(c) if {
	amp(c)
	common.creates_or_updates(c)
	c.change.after.alias == amp_alias
}

allowed(c) if {
	amp(c)
	common.deletes(c)
	c.change.before.alias == amp_alias
}

safe("aws_s3_bucket", after) if {
	after.force_destroy == false
}

safe("aws_s3_bucket_public_access_block", after) if {
	after.block_public_acls == true
	after.block_public_policy == true
	after.ignore_public_acls == true
	after.restrict_public_buckets == true
}

safe("aws_s3_bucket_ownership_controls", after) if {
	after.rule[0].object_ownership == "BucketOwnerEnforced"
}

safe("aws_s3_bucket_server_side_encryption_configuration", after) if {
	after.rule[0].apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
}

safe("aws_s3_bucket_policy", after) if {
	doc := json.unmarshal(after.policy)
	count(doc.Statement) == 1
	statement := doc.Statement[0]
	statement.Effect == "Deny"
	statement.Principal == "*"
	statement.Action == "s3:*"
	{r | some r in statement.Resource} == {bucket_arn(after.bucket), concat("", [bucket_arn(after.bucket), "/*"])}
	statement.Condition == {"Bool": {"aws:SecureTransport": "false"}}
}

default result := {"decision": "Deny", "reason": "Bucket ou recurso fora do contrato privado do lab", "covered": []}

result := {"decision": "RequireApproval", "reason": "Observabilidade exige revisão humana", "covered": [c.address | some c in common.spoke_changes]} if {
	common.spoke_context("observability")
	every c in common.spoke_changes {
		allowed(c)
	}
}
