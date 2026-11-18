-- stub_codec.lua -- CBOR/Deflate/Base64 test double helpers for tests/stub.lua.

return function(S)
	local function deepCopy(v)
		if type(v) ~= "table" then
			return v
		end
		local copy = {}
		for k, item in pairs(v) do
			copy[k] = deepCopy(item)
		end
		return copy
	end
	S.cbor, S.codecFail = {}, {}
	Enum.CompressionMethod = { Deflate = 0 }
	C_EncodingUtil = {
		SerializeCBOR = function(v)
			if S.codecFail.serialize then
				return nil
			end
			S.cbor[#S.cbor + 1] = deepCopy(v)
			return "CBOR" .. #S.cbor
		end,
		DeserializeCBOR = function(text)
			local id = type(text) == "string" and tonumber(text:match("^CBOR(%d+)$"))
			return id and S.cbor[id] and deepCopy(S.cbor[id]) or nil
		end,
		CompressString = function(text)
			return not S.codecFail.compress and text:reverse() or nil
		end,
		DecompressString = function(text)
			return type(text) == "string" and text:reverse() or nil
		end,
		EncodeBase64 = function(text)
			return not S.codecFail.encode
					and (text:gsub(".", function(c)
						return string.format("%02x", c:byte())
					end))
				or nil
		end,
		DecodeBase64 = function(text)
			if type(text) ~= "string" or #text % 2 ~= 0 or text:find("[^0-9a-f]") then
				return nil
			end
			return (text:gsub("..", function(h)
				return string.char(tonumber(h, 16))
			end))
		end,
	}
end
