Host := [].{
	Result : {
		matched : Bool,
		named : Bool,
		local : List(U8),
		domain : List(U8),
		address : List(U8),
		display : List(U8),
	}

	compile! : U8, List(U8) => {}
	decode! : List(U8) => List(U8)
	run! : U8, List(U8) => Result
}
