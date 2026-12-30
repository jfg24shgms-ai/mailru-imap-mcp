"""Offline handshake test. No actual mail login or user data is used."""
import asyncio
from pathlib import Path
import sys
import unittest
try:
    from mcp import ClientSession, StdioServerParameters
    from mcp.client.stdio import stdio_client
except ImportError:
    ClientSession = None

@unittest.skipIf(ClientSession is None, "Install requirements first")
class MCPTest(unittest.TestCase):
    def test_tool_surface(self):
        async def run():
            params=StdioServerParameters(command=sys.executable,args=[str(Path(__file__).with_name("mailru_mcp.py"))])
            async with stdio_client(params) as (read,write):
                async with ClientSession(read,write) as session:
                    await session.initialize()
                    tools=(await session.list_tools()).tools
                    self.assertEqual({x.name for x in tools},{"mailbox_folders","recent_messages","search_messages","read_email","propose_cleanup"})
                    self.assertTrue(all(t.annotations and t.annotations.readOnlyHint for t in tools))
        asyncio.run(asyncio.wait_for(run(),timeout=20))

if __name__=="__main__": unittest.main()
