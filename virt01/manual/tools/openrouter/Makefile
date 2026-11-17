.PHONY: deploy deploy-mirror test

deploy:
	kubectl apply -k .

deploy-mirror:
	kubectl apply -k .
	kubectl apply -f overlays/mirror/nginx-configmap-mirror.yaml
	kubectl apply -k overlays/mirror

test:
	./test-openrouter-proxy.sh
