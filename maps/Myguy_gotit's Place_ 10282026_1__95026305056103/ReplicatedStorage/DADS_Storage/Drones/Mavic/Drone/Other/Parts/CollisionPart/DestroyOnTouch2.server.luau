local deb = false

script.Parent.Touched:Connect(function()
	if not deb then
		deb = true
		script.Parent.Parent.Parent.DestroyScript.Disabled = false
	end
end)