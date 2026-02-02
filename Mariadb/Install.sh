# Step 1: Run the Playbook
# Test connection first
ansible -i inventory.ini database_servers -m ping

# Run with check mode first
ansible-playbook -i inventory site.yml --check


# Execute the playbook
ansible-playbook -i inventory site.yml 

ansible-playbook -i "192.168.100.73," -m ping
ansible-playbook -i "192.168.100.73," playbook.yml