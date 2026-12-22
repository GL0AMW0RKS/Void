import os
import void_api

api = void_api.load(os.environ["VOID_LIB"])
print(api.combine(8, 2), api.scale(2))
