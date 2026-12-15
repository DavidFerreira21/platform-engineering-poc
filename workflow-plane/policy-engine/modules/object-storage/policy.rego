package policy_modules.object_storage

import rego.v1

import data.policy_modules.common

context := json.unmarshal(input.context)
bucket_name := sprintf("%s-%s-%s-cartoes-faturas", [context.variables.entity, context.variables.environment, context.target.accountId])
bucket_arn := sprintf("arn:aws:s3:::%s", [bucket_name])

addresses := {
	"module.object_storage.aws_s3_bucket.this": "aws_s3_bucket",
	"module.object_storage.aws_s3_bucket_public_access_block.this": "aws_s3_bucket_public_access_block",
	"module.object_storage.aws_s3_bucket_ownership_controls.this": "aws_s3_bucket_ownership_controls",
	"module.object_storage.aws_s3_bucket_server_side_encryption_configuration.this": "aws_s3_bucket_server_side_encryption_configuration",
	"module.object_storage.aws_s3_bucket_policy.tls_only": "aws_s3_bucket_policy",
}

managed(c) if {
	c.mode == "managed"
	c.type == addresses[c.address]
}

allowed(c) if {
	c.mode == "data"
	c.type == "aws_partition"
	c.address == "module.object_storage.data.aws_partition.current"
	c.change.actions == ["read"]
}

allowed(c) if {
	managed(c)
	common.deletes(c)
}

allowed(c) if {
	managed(c)
	common.creates_or_updates(c)
	c.change.after.bucket == bucket_name
	safe(c.type, c.change.after)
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
	{r | some r in statement.Resource} == {bucket_arn, concat("", [bucket_arn, "/*"])}
	statement.Condition == {"Bool": {"aws:SecureTransport": "false"}}
}

default result := {"decision": "Deny", "reason": "Bucket ou recurso fora do contrato privado do lab", "covered": []}

result := {"decision": "RequireApproval", "reason": "ObjectStorage exige revisão humana", "covered": [c.address | some c in common.spoke_changes]} if {
	common.spoke_context("object-storage")
	every c in common.spoke_changes {
		allowed(c)
	}
}
