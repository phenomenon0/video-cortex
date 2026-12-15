#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-08-two-thread-lockstitch-seam
// Balanced 301 lockstitch | oblique section through two cloth plies.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uLightMode,uCamMode;
uniform float uOpen,uLoop;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359;
const float TAU=6.28318530718;
float sat(float x) { return clamp(x,0.,1.); }
float sq(float x) { return x*x; }
float hash(vec2 p) {
    vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
mat2 turn(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
float aa(float d,float footprint) { return 1.-smoothstep(-footprint*.55,footprint*.55,d); }
float band(float phase,float footprint) { return cos(phase)*exp(-.11*sq(min(footprint,12.))); }
vec3 spline(vec3 a,vec3 b,vec3 c,vec3 d,float t) {
    return .5*((2.*b)+(-a+c)*t+(2.*a-5.*b+4.*c-d)*t*t+(-a+3.*b-3.*c+d)*t*t*t);
}

// Orthographic depth test for a round swept yarn. Arc length transports the ply
// phase across segment boundaries; the normal is reconstructed from the tube.
struct Yarn {
    float z, coverage, side, crown, phase;
    vec3 normal, dye,axis;
};
Yarn emptyYarn() { return Yarn(-1000.,0.,0.,0.,0.,vec3(0,0,1),vec3(0),vec3(1,0,0)); }
void strand(inout Yarn hit,vec2 p,vec3 a,vec3 b,float radius,float u,float pitch,
            float fp,vec3 dye,vec3 ta,vec3 tb) {
    vec3 v=b-a;
    float len=max(length(v),.00001);
    vec3 axis=v/len;
    float projected=max(dot(v.xy,v.xy),.0000001);
    float along=dot(p-a.xy,v.xy)/projected;
    vec2 across=vec2(-v.y,v.x)/sqrt(projected);
    float signedDistance=dot(p-a.xy,across);
    float dist=length(p-a.xy-sat(along)*v.xy);
    if(dist>radius+.6*fp) return;
    // Front intersection of an orthographic ray with the infinite cylinder.
    // Beyond a segment end the spherical cap closes the sweep continuously.
    float height=sqrt(max(0.,radius*radius-signedDistance*signedDistance))*len/sqrt(projected);
    float t=along+height*v.z/(len*len);
    float z=a.z+along*v.z+height;
    if(t<0. || t>1.) {
        t=sat(t);
        vec3 end=a+t*v;
        vec2 radial=p-end.xy;
        z=end.z+sqrt(max(0.,radius*radius-dot(radial,radial)));
    }
    float coverage=aa(dist-radius,fp);
    if(coverage<.002) return;
    // Fractional edge samples must not punch holes in a solid lower strand.
    float depth=z-(1.-coverage)*radius;
    if(depth<=hit.z) return;
    vec3 n=normalize(vec3(p,z)-(a+t*v)+vec3(0.,0.,.000001));
    axis=normalize(mix(ta,tb,t));
    across=normalize(vec2(-axis.y,axis.x));
    float side=clamp(dot(n.xy,across),-1.,1.);
    float helix=(u+t*len+radius*dot(n,axis))*pitch+3.*asin(side);
    float seam=exp(-4.*(1.+cos(helix)));
    coverage*=aa(abs(side)*radius-radius+radius*.055*seam,fp);
    n=normalize(n+vec3(across,0.)*.42*sin(helix)*(1.+seam)*exp(-.10*sq(min(pitch*fp,10.))));
    hit=Yarn(depth,coverage,side,max(0.,n.z),helix,n,dye,axis);
}
vec3 L,H;
float fp;
vec3 point(int k,float s){
    float a=float(k-10)*PI/12.;
    float d=k<4?-1.:1.;
    vec3 v=vec3(.044*sin(a),.031-.062*cos(a),.044*sin(a));
    if(k<4||k>16){
        int i=min(k,20-k);
        v=i<=0?vec3(.50*d,.269,0.):i==1?vec3(.219*d,.269,0.):i==2?vec3(.110*d,.246,.021*d):vec3(.049*d,.159,.042*d);
    }
    return v*vec3(1,s,s);
}
void path(inout Yarn hit,vec2 p,float s,vec3 dye){
    float u=0.;
    if(abs(p.y)>.312||p.y*s<-.071||(abs(p.x)>.17&&p.y*s<.20))return;
    vec3 ta=vec3(1,0,0);
    for(int i=0;i<20;i++){
        vec3 b=point(i,s),c=point(i+1,s),prev=b;
        int steps=i>=4&&i<16?2:16;
        for(int j=1;j<=steps;j++){
            vec3 next=spline(point(i-1,s),b,c,point(i+2,s),float(j)/float(steps));
            vec3 after=j==steps?point(i+2,s):spline(point(i-1,s),b,c,point(i+2,s),float(j+1)/float(steps));
            vec3 tb=i==19&&j==steps?vec3(1,0,0):normalize(normalize(next-prev)+normalize(after-next));
            strand(hit,p,prev,next,.031,u,115.655603,fp,dye,ta,tb);
            ta=tb;
            u+=length(next-prev);prev=next;
        }
    }
}
float light(vec3 n){return .26+.8*max(0.,dot(n,L));}
vec3 sewing(Yarn h){

    float phi=h.phase;
    float groove=exp(-3.5*(1.+cos(phi)));
    float fiber=band(phi*6.+h.side*19.,fp*950.);
    float streak=band(phi*9.+h.side*23.+1.2*sin(phi*2.),fp*1480.);
    vec3 T=normalize(h.axis+.52*cross(h.normal,h.axis));
    float gleam=exp(-sq(dot(H,T)/.29))*pow(sat(dot(H,h.normal)),4.);
    float rim=pow(1.-sat(h.crown),3.);
    vec3 c=h.dye*(.12+.98*sat(dot(L,h.normal)))+vec3(.53,.47,.38)*gleam+.08*rim;
    return c*(1.-.62*groove)*(1.+.19*fiber+.12*streak);

}
vec3 indigo=vec3(.069,.157,.25);

const float pitch=.125;
vec2 crimp(vec2 p){
    return p+.11*vec2(noise(p*.54),noise(p*.49+53.))-.055;
}
vec3 face(vec2 p,float s){
    vec2 g=crimp(vec2(p.x/pitch+.5,(p.y-.125*s)/.125)+vec2(s<0.?.08:0.,0.));
    float t=floor(g.x+.5);
    float f=g.x-t;
    vec2 q=vec2(f*2.04,(g.y+.43*cos(PI*t))*1.90);
    q.y+=.13*(noise(g*4.)-.5);
    float seed=hash(vec2(t,s));
    float r=length(q)+.145*(noise(q*7.+seed*13.)-.5);
    float h=.49*cos(PI*g.x);
    float y=(g.y-h)*1.92+.087*(noise(g*5.)-.5);
    float edge=abs(y);
    float arch=sqrt(max(0.,1.-y*y));
    vec3 n=normalize(vec3(1.14*sin(PI*g.x)*y,y,arch));
    float fil=noise(vec2(g.x*5.,y*26.+g.x*8.));
    vec3 a=indigo*light(n)*(.67+.33*arch)*(.35+1.16*fil)*(.65+.64*noise(g*1.5));
    float crown=sqrt(max(0.,1.-r*r));
    vec2 swirl=turn(1.08*r+seed*TAU)*q;
    float fibres=noise(swirl*15.+seed*54.)+.51*(noise(swirl*6.)-.5);
    vec3 b=vec3(.17,.265,.355)*(.74+.46*seed)*(.24+.76*crown)*(.46+1.05*fibres)*light(normalize(vec3(.55*q,crown)));
    float behind=(g.y+h)*1.94;
    vec3 under=indigo*(.18+.44*sqrt(max(0.,1.-behind*behind)))*(.46+noise(vec2(g.x*7.,behind*23.)));
    vec3 c=mix(under,a,aa(edge-1.-.07*(fil-.5),fp*16.));
    c*=1.-.75*exp(-abs(r-1.)*5.);
    return mix(c,b,aa(r-1.,fp*18.))*(.48+.52*smoothstep(0.,.041,abs(p.y)));
}

// Crimped warp and filling. Intersect from the front so nearer crowns
// hide the lower stretches of yarn in this oblique projection.
vec3 clothDepth(vec2 p){
    vec2 g=crimp(p/pitch+vec2(.5,0.));
    vec2 i=floor(g+.5),f=g-i;
    float k=1.-2.*mod(i.x+i.y,2.);
    vec2 arc=sqrt(max(vec2(0.),1.-3.84*f*f));
    vec2 z=arc*.51+vec2(-k,k)*.48*cos(PI*f.yx);
    return vec3((max(z.x,z.y)-1.)*.074,z);
}
vec3 surface(vec2 p){
    vec2 g=crimp(p/pitch+vec2(.5,0.));
    vec2 i=floor(g+.5),f=g-i;
    float k=1.-2.*mod(i.x+i.y,2.);
    vec2 arc=sqrt(max(vec2(0.),1.-3.84*f*f));
    vec2 z=clothDepth(p).yz;
    bool warp=z.y>z.x;
    float y=warp?f.y:f.x;
    float a=warp?arc.y:arc.x;
    float slope=warp?k*sin(PI*f.x):-k*sin(PI*f.y);
    vec3 n=normalize(vec3(warp?slope*a:2.*y,a+.001,warp?-2.*y:-slope*a));
    float u=warp?g.x:g.y;
    float fil=noise(vec2(u*4.,y*38.+u*7.));
    vec3 T=normalize(warp?vec3(1.,-slope,.27):vec3(.27,slope,-1.));
    float sheen=.057*exp(-sq(dot(T,H)/.33))*sat(dot(n,L));
    float occl=.32+.68*smoothstep(.36,.93,max(z.x,z.y));
    return ((warp?indigo:vec3(.093,.19,.27))*light(n)+sheen)*(.48+.99*fil)*(.67+.6*noise(g*.78))*occl;
}
// Short bent ends anchored in local cloth coordinates.
float lint(vec2 p){
    float sum=0.;
    for(int j=0;j<5;j++){
        vec2 uv=turn(float(j)*1.86)*p/.046+float(j)*17.;
        vec2 id=floor(uv+.5),f=uv-id;
        float t=hash(id);
        float y=f.y-(.07+.18*t)*sin(f.x*5.+t*TAU);
        float width=max(.014,fp/.046);
        sum+=smoothstep(.27,.94,t)*(1.-smoothstep(.22,.47,abs(f.x)))*exp(-sq(y/width))*.014/width;
    }
    return sum;
}
vec3 sampleCloth(vec2 coord){
    float phase=TAU*fract(uTime/3.);
    L=normalize(vec3(1.42*sin(phase+2.5),.76+.48*cos(phase),.74+.52*sin(phase)));
    if(uLightMode==2)L=normalize(vec3(-1,.24,.1));
    if(uLightMode==3)L=normalize(vec3(.25,.7,-.8));
    H=normalize(L+vec3(0,0,1));
    fp=(uCamMode==1?.70:1.86)/uResolution.y;
    vec2 p=turn(-.19)*(coord-.5*uResolution)*fp;
    p.y+=.115-.070*sin(2.5*p.x+.5);
    if(uCamMode==1)p.y-=.075;
    float x=fract(p.x+.5)-.5;
    float dent=(.032+.012*hash(vec2(floor(p.x+.5),7.)))*exp(-sq(x/.125));
    float s=p.y>=0.?1.:-1.;
    float y=p.y/(1.-4.*dent);
    // Spread the cut filling yarns to either side of the puncture.
    float shifted=p.x-.036*sin(12.*x)*exp(-sq(x/.134));
    vec3 c=vec3(.052,.047,.045)*(.47+.23*p.y+.46*exp(-sq(p.x+.8)-sq(p.y-.6))+.05*noise(p*9.));
    c*=1.-.84*exp(-sq((p.y+.28)/.155));
    float hems=.018*(noise(vec2(p.x*13.,s))-.5)+.009*(noise(vec2(p.x*110.,s))-.5);

    float z=(p.y-.25)/.34;
    float back=1.03+hems*1.1;
    if(z>-.27&&z<back){
        float lo=max(0.,z),hi=lo;
        for(int j=0;j<22;j++){
            float val=.34*(hi-z)-dent*exp(-sq(hi/.24))+clothDepth(vec2(shifted+(p.x-shifted)*smoothstep(0.,.21,hi),hi)).x;
            if(val>=0.||hi>=back)break;
            lo=hi;hi+=.013;
        }
        for(int j=0;j<5;j++){
            float mid=(lo+hi)*.5;
            if(.34*(mid-z)-dent*exp(-sq(mid/.24))+clothDepth(vec2(shifted+(p.x-shifted)*smoothstep(0.,.21,mid),mid)).x<0.)lo=mid;
            else hi=mid;
        }
        if(hi<back)c=surface(vec2(shifted+(p.x-shifted)*smoothstep(0.,.21,hi),hi))*(1.-.37*smoothstep(.45,1.,hi));
    }
    if(abs(y)<.25+hems)c=face(vec2(shifted,y),s)*(.14+.86*smoothstep(.049,.144,abs(x)));
    c*=1.-.69*exp(-sq((abs(p.y)-.248+dent)/.052));
    float fuzz=lint(p)*(.53+.92*noise(p*23.));
    float halo=1.-smoothstep(-.004,.023,max(-p.y-.25+dent,p.y-.592));
    c+=vec3(.072,.114,.16)*fuzz*halo*(.29+.62*smoothstep(.006,.12,c.b));
    Yarn a=emptyYarn(),b=emptyYarn();
    vec2 q=vec2(x,p.y+s*dent*smoothstep(.09,.245,abs(p.y)));
    path(a,q,1.,vec3(1.32,.084,.018));
    path(b,q,-1.,vec3(1.42,.93,.40));
    float occl=exp(-sq((abs(x)-.043)/.047))*(1.-smoothstep(.13,.23,abs(p.y)));
    c*=1.-.6*occl;
    // Soft occlusion where the two bights embrace.
    float nearLock=exp(-sq(x/.073)-sq(p.y/.078));
    if(a.z<b.z){Yarn tmp=a;a=b;b=tmp;}
    if(b.coverage>0.)c=mix(c,sewing(b)*.31,b.coverage);
    if(a.coverage>0.)c=mix(c,sewing(a)*(1.-nearLock*(.22+.43*(1.-a.crown))),a.coverage);
    if(a.coverage>.0){
        float grain=noise(vec2(sin(a.phase)*5.+a.side*4.,cos(a.phase)*5.-a.side*7.));
        c*=.76+.48*grain;
    }
    // Filmic response after fibre and cavity lighting (Narkowicz).
    c=max(c,vec3(.0001))*.79+.003;
    c=sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    return c;
}
void main(){
    vec2 offset=vec2(.23,-.27);
    fragColor=vec4(.5*(sampleCloth(gl_FragCoord.xy-offset)+sampleCloth(gl_FragCoord.xy+offset)),1);
}
