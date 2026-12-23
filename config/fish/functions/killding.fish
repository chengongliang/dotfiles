function killding -d "强杀钉钉全部进程，并关闭 niri 里残留的钉钉窗口"
	# 先杀进程（窗口随 Wayland surface 一起消失），再兜底扫掉幽灵窗口
	pkill -9 -f dingtalk

	niri msg -j windows 2>/dev/null \
		| jq -r '.[] | select(((.app_id // "") + " " + (.title // "")) | test("dingtalk"; "i")) | .id' \
		| while read -l id
		niri msg action close-window --id $id
	end
end