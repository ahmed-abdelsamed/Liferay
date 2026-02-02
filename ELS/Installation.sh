# Create inventory
echo "192.168.100.72" > hosts

# Run playbook
ansible-playbook -i hosts elasticsearch_install.yml \
  -e "elastic_password=MyPass123 heap_size=2g install_kibana=true"

# With vault for passwords
ansible-vault create secrets.yml
# Add: elastic_password: "secret" and kibana_password: "secret"
ansible-playbook -i hosts elasticsearch_install.yml --ask-vault-pass