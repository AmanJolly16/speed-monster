--!strict
--[[
    Signal.luau
    A lightweight, pure-Luau Signal implementation for decoupled event dispatching.
]]

export type Connection = {
	Disconnect: (self: Connection) -> (),
	Connected: boolean,
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
	Wait: (self: Signal<T...>) -> T...,
	Destroy: (self: Signal<T...>) -> (),
}

type Node<T...> = {
	Handler: (T...) -> (),
	Next: Node<T...>?,
	Prev: Node<T...>?,
	Disconnected: boolean,
}

local Signal = {}
Signal.__index = Signal

function Signal.new<T...>(): Signal<T...>
	local self = setmetatable({
		_head = nil :: Node<T...>?,
		_tail = nil :: Node<T...>?,
	}, Signal)
	return (self :: any) :: Signal<T...>
end

function Signal:Connect(handler: (...any) -> ()): Connection
	local node: Node<...any> = {
		Handler = handler,
		Next = nil,
		Prev = self._tail,
		Disconnected = false,
	}

	if self._tail then
		self._tail.Next = node
		self._tail = node
	else
		self._head = node
		self._tail = node
	end

	local connection: Connection
	connection = {
		Connected = true,
		Disconnect = function(conn: Connection)
			if not conn.Connected or node.Disconnected then
				return
			end
			conn.Connected = false
			node.Disconnected = true

			if node.Prev then
				node.Prev.Next = node.Next
			else
				self._head = node.Next
			end

			if node.Next then
				node.Next.Prev = node.Prev
			else
				self._tail = node.Prev
			end
		end,
	}

	return connection
end

function Signal:Once(handler: (...any) -> ()): Connection
	local connection: Connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		handler(...)
	end)
	return connection
end

function Signal:Fire(...: any): ()
	local current = self._head
	while current do
		local nextNode = current.Next
		if not current.Disconnected then
			task.spawn(current.Handler, ...)
		end
		current = nextNode
	end
end

function Signal:Wait(): ...any
	local thread = coroutine.running()
	local connection: Connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end

function Signal:Destroy(): ()
	local current = self._head
	while current do
		current.Disconnected = true
		current = current.Next
	end
	self._head = nil
	self._tail = nil
end

return Signal
