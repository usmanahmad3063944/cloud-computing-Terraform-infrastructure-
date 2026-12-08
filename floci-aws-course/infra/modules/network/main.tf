# Network module: one VPC, its subnets, an internet gateway, a NAT gateway and two route tables.
# Floci note: Floci STORES routes, the IGW and the NAT gateway so you can see and inspect them, but it
# does not route packets through them. On real AWS they decide where traffic can go.

# Group the subnets by tier, so the rest of the file can say "all public subnets" etc.
locals {
  public_subnets  = { for k, s in var.subnets : k => s if s.tier == "public" }
  private_subnets = { for k, s in var.subnets : k => s if s.tier != "public" }
}

# The VPC: our own private network inside AWS. Nothing can reach it until we add gateways and routes.
resource "aws_vpc" "this" {
  # The address range every subnet is carved from.
  cidr_block = var.vpc_cidr
  # Let AWS's DNS server answer inside the VPC (needed for service names like db.todo.local later).
  enable_dns_support = true
  # Give resources DNS names as well as IP addresses.
  enable_dns_hostnames = true

  tags = { Name = "${var.name}-vpc" }
}

# One subnet per entry in var.subnets. for_each creates them all from one block,
# and the map key ("public-a", "app-b", ...) becomes part of each resource address.
resource "aws_subnet" "this" {
  for_each = var.subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az
  # Only public subnets hand out public IP addresses automatically.
  map_public_ip_on_launch = each.value.tier == "public"

  tags = {
    Name = "${var.name}-${each.key}"
    # Tier tag so you can filter subnets by role in the CLI or UI.
    Tier = each.value.tier
  }
}

# Internet gateway: the VPC's door to the internet. Public subnets route 0.0.0.0/0 through it.
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-igw" }
}

# Elastic IP: a fixed public address for the NAT gateway.
resource "aws_eip" "nat" {
  # "vpc" domain = an address for use inside a VPC (the only kind new accounts get).
  domain = "vpc"
  tags   = { Name = "${var.name}-nat-eip" }

  # On real AWS the EIP needs the internet gateway to exist first.
  depends_on = [aws_internet_gateway.this]
}

# NAT gateway: lets private subnets start connections OUT to the internet (e.g. to download updates)
# while nothing on the internet can start a connection IN. It must sit in a public subnet.
resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.this[var.nat_subnet].id
  tags          = { Name = "${var.name}-nat" }

  depends_on = [aws_internet_gateway.this]
}

# Public route table: "anything not inside the VPC goes to the internet gateway".
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.name}-rt-public" }
}

# Private route table: "anything not inside the VPC goes to the NAT gateway" (outbound only).
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this.id
  }

  tags = { Name = "${var.name}-rt-private" }
}

# Attach every public subnet to the public route table.
resource "aws_route_table_association" "public" {
  for_each       = local.public_subnets
  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.public.id
}

# Attach every app and db subnet to the private route table.
resource "aws_route_table_association" "private" {
  for_each       = local.private_subnets
  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.private.id
}
