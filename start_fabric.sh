#!/bin/bash
export PATH=/home/jamal/fabric/fabric-samples/bin:/home/jamal/go121/bin:/usr/local/bin:/usr/bin:/bin
export GOPATH=/home/jamal/gopath
export FABRIC_CFG_PATH=/home/jamal/fabric/fabric-samples/config
export IMAGETAG=2.4
export CA_IMAGETAG=1.5
export DOCKER_SOCK=/var/run/docker.sock

echo "docker-compose: $(docker-compose --version 2>&1 | head -1)"

cd /home/jamal/fabric/fabric-samples/test-network
./network.sh down 2>&1
./network.sh up createChannel -c mychannel -i 2.4 2>&1
