terraform {
    required_providers {
       azurerm = {
        source = "hashicorp/azurerm"
        version = "~> 4.0"
      }
    }
}

provider "azurerm" {
  features {}
}

variable "server_port" {
  description = "The port that the server will use for http requests"
  type = number
  default = 8080
}

# output "public_ip" {
#   value = azurerm_linux_virtual_machine.exmaple.public_ip_address
#   description = "The public ip_address of the webserver"
# }

locals {
  vm_custom_data = base64encode(
    <<-EOF
    #!/bin/bash
    echo "Hello, World!" > index.html
    nohup busybox httpd -f -p ${var.server_port} &
    EOF
  )

}

resource "azurerm_resource_group" "example" {
  name = "rg-terraform-example"
  location = "France Central"
}

resource "azurerm_virtual_network" "example" {
  name = "vnet-example"
  address_space = ["10.0.0.0/16"]
  location = azurerm_resource_group.example.location
  resource_group_name = azurerm_resource_group.example.name
}

resource "azurerm_subnet" "example" {
  name = "snet-example"
  resource_group_name = azurerm_resource_group.example.name
  virtual_network_name = azurerm_virtual_network.example.name
  address_prefixes = ["10.0.1.0/24"]
}

resource "azurerm_subnet" "appgw" {
  name = "snet-appgw"
  resource_group_name = azurerm_resource_group.example.name
  virtual_network_name = azurerm_virtual_network.example.name
  address_prefixes = ["10.0.2.0/24"]
}

resource "azurerm_public_ip" "appgw" {
  name = "pip-appgw-example"
  resource_group_name = azurerm_resource_group.example.name
  location = azurerm_resource_group.example.location
  sku = "Standard"
  allocation_method = "Static"
}

resource "azurerm_application_gateway" "example" {
  name = "appgw-example"
  resource_group_name = azurerm_resource_group.example.name
  location = azurerm_resource_group.example.location

  sku {
    name = "Standard_v2"
    tier = "Standard_v2"
    capacity = 2
  }

  gateway_ip_configuration {
    name = "gateway-ip-config"
    subnet_id = azurerm_subnet.appgw.id
  }

  frontend_port {
    name = "port-80"
    port = 80
  }

  frontend_ip_configuration {
    name = "frontend-ip"
    public_ip_address_id = azurerm_public_ip.appgw.id
  }

  backend_address_pool {
    name = "beap-vmss"
  }

  probe {
    name = "probe-http"
    protocol = "Http"
    path = "/"
    host = "127.0.0.1"
    interval = 15
    timeout = 3
    unhealthy_threshold = 2
    pick_host_name_from_backend_http_settings = false

    match {
      status_code = [ "200" ]
    }
  }

  backend_http_settings {
    name = "be_htst-8080"
    cookie_based_affinity = "Disabled"
    port = var.server_port
    protocol = "Http"
    request_timeout = 20
    probe_name = "probe-http"
  }

  http_listener {
    name = "listener-http-80"
    frontend_ip_configuration_name = "frontend-ip"
    frontend_port_name = "port-80"
    protocol = "Http"
  }

  request_routing_rule {
    name = "rule-all-trafic"
    priority = 100
    rule_type = "Basic"
    http_listener_name = "listener-http-80"
    backend_address_pool_name = "beap-vmss"
    backend_http_settings_name = "be_htst-8080"
  }
}

output "appgw_public_ip" {
  value = azurerm_public_ip.appgw.ip_address
  description = "Azure Application Gateway IP address"
}

# resource "azurerm_network_interface" "example" {
#   name = "nic-example"
#   location = azurerm_resource_group.example.location
#   resource_group_name = azurerm_resource_group.example.name
#
#   ip_configuration {
#     name = "internal"
#     subnet_id = azurerm_subnet.example.id
#     private_ip_address_allocation = "Dynamic"
#     public_ip_address_id = azurerm_public_ip.exmaple.id
#   }
# }

resource "azurerm_network_security_group" "web" {
  name = "nsg-web-8080"
  location = azurerm_resource_group.example.location
  resource_group_name = azurerm_resource_group.example.name

  security_rule {
    name = "AllowHTTP8080"
    priority = 100
    direction = "Inbound"
    access = "Allow"
    protocol = "Tcp"
    source_port_range = "*"
    destination_port_range = "${var.server_port}"
    source_address_prefix = "*"
    destination_address_prefix = "*"
  }
  
  security_rule {
    name = "AllowSSH"
    priority = 110
    direction = "Inbound"
    access = "Allow"
    protocol = "Tcp"
    source_port_range = "*"
    destination_port_range = "22"
    source_address_prefix = "196.74.52.126/32"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "web" {
  subnet_id = azurerm_subnet.example.id
  network_security_group_id = azurerm_network_security_group.web.id
}

# resource "azurerm_public_ip" "exmaple" {
#   name = "pip-vm-example"
#   location = azurerm_resource_group.example.location
#   resource_group_name = azurerm_resource_group.example.name
#   allocation_method = "Static"
#   sku = "Standard"
# }

resource "terraform_data" "custom_data_trigger" {
  input = local.vm_custom_data
}

# resource "azurerm_linux_virtual_machine" "exmaple" {
#   name = "vm-example"
#   resource_group_name = azurerm_resource_group.example.name
#   location = azurerm_resource_group.example.location
#   size = "Standard_D2s_v3"
#   admin_username = "ubuntu"
#
#   network_interface_ids = [
#     azurerm_network_interface.example.id
#   ]
#
#   admin_ssh_key {
#     username = "ubuntu"
#     public_key = file("~/.ssh/id_ed25519.pub")
#   }
#
#   custom_data = local.vm_custom_data
#
#   os_disk {
#     caching = "ReadWrite"
#     storage_account_type = "Standard_LRS"
#   }
#   
#   source_image_reference {
#     publisher = "Canonical"
#     offer = "ubuntu-24_04-lts"
#     sku = "server"
#     version = "latest"
#   }
#
#   # lifecycle {
#   #   replace_triggered_by = [ 
#   #     terraform_data.custom_data_trigger,
#   #   ]
#   # }
#
#   tags = {
#     Environment = "lab"
#     ManagedBy = "terraform"
#   }
# }
resource "azurerm_linux_virtual_machine_scale_set" "example" {
  name = "vmss-example"
  resource_group_name = azurerm_resource_group.example.name
  location = azurerm_resource_group.example.location
  sku = "Standard_D2s_v3"
  instances = 2
  admin_username = "ubuntu"
  custom_data = (local.vm_custom_data)

  admin_ssh_key {
    username = "ubuntu"
    public_key = file("~/.ssh/id_ed25519.pub")
  }

  source_image_reference {
    publisher = "Canonical"
    offer = "ubuntu-24_04-lts"
    sku = "server"
    version = "latest"
  }

  os_disk {
    storage_account_type = "Standard_LRS"
    caching = "ReadWrite"
  }

  network_interface {
    name = "nic-example"
    primary = true

    ip_configuration {
      name      = "internal"
      primary   = true
      subnet_id = azurerm_subnet.example.id
      application_gateway_backend_address_pool_ids = [
        for pool in azurerm_application_gateway.example.backend_address_pool :
        pool.id if pool.name == "beap-vmss"
      ]
    }
  }

  tags = {
    Name = "terraform-vmss-example"
  }
}

resource "azurerm_monitor_autoscale_setting" "vmss" {
  name = "autoscale-vmss-example"
  resource_group_name = azurerm_resource_group.example.name
  location = azurerm_resource_group.example.location
  target_resource_id = azurerm_linux_virtual_machine_scale_set.example.id
  
  profile {
    name = "default"

    capacity {
      default = 2
      minimum = 2
      maximum = 10
    }
  }
}
